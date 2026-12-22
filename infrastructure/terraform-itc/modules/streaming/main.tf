variable "project_name" { type = string }
variable "bucket_arn" { type = string }
variable "bucket_name" { type = string }
variable "topic_arn" { type = string }
variable "enable_schedule" { type = bool }

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}
resource "aws_kinesis_stream" "events" {
  name             = "${var.project_name}-events"
  shard_count      = 1
  retention_period = 24
  encryption_type  = "KMS"
  kms_key_id       = "alias/aws/kinesis"
  stream_mode_details { stream_mode = "PROVISIONED" }
}
resource "aws_sqs_queue" "failed_batches" {
  name                      = "${var.project_name}-stream-failures"
  message_retention_seconds = 1209600
  sqs_managed_sse_enabled   = true
}
locals {
  # Async scheduler events are synthetic; no database connection.
  handlers = {
    producer = { name = "${var.project_name}-stream-producer", file = "producer.py" }
    consumer = { name = "${var.project_name}-stream-consumer", file = "consumer.py" }
  }
}
data "archive_file" "function" {
  for_each    = local.handlers
  type        = "zip"
  source_file = "${path.root}/../../src/streaming/${each.value.file}"
  output_path = "${path.root}/.terraform/stream-${each.key}.zip"
}
resource "aws_cloudwatch_log_group" "function" {
  for_each          = local.handlers
  name              = "/aws/lambda/${each.value.name}"
  retention_in_days = 14
}
resource "aws_iam_role" "function" {
  for_each           = local.handlers
  name               = "${each.value.name}-role"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "lambda.amazonaws.com" } }] })
}
resource "aws_iam_role_policy" "logging" {
  for_each = local.handlers
  role     = aws_iam_role.function[each.key].name
  policy   = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${aws_cloudwatch_log_group.function[each.key].arn}:*" }] })
}
resource "aws_iam_role_policy" "producer" {
  role   = aws_iam_role.function["producer"].name
  policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Action = ["kinesis:PutRecord"], Resource = aws_kinesis_stream.events.arn }] })
}
resource "aws_iam_role_policy" "consumer" {
  role = aws_iam_role.function["consumer"].name
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Effect = "Allow", Action = ["kinesis:DescribeStream", "kinesis:DescribeStreamSummary", "kinesis:GetRecords", "kinesis:GetShardIterator", "kinesis:ListShards"], Resource = aws_kinesis_stream.events.arn },
    { Effect = "Allow", Action = ["kinesis:ListStreams"], Resource = "*" },
    { Effect = "Allow", Action = ["s3:PutObject"], Resource = ["${var.bucket_arn}/streaming/*", "${var.bucket_arn}/quarantine/streaming/*"] },
    { Effect = "Allow", Action = ["sns:Publish"], Resource = var.topic_arn },
    { Effect = "Allow", Action = ["sqs:SendMessage"], Resource = aws_sqs_queue.failed_batches.arn }
  ] })
}
resource "aws_lambda_function" "function" {
  for_each         = local.handlers
  function_name    = each.value.name
  runtime          = "python3.12"
  handler          = "${each.key}.lambda_handler"
  role             = aws_iam_role.function[each.key].arn
  filename         = data.archive_file.function[each.key].output_path
  source_code_hash = data.archive_file.function[each.key].output_base64sha256
  timeout          = 30
  memory_size      = 128
  environment {
    variables = each.key == "producer" ? { STREAM_NAME = aws_kinesis_stream.events.name } : {
      BUCKET_NAME = var.bucket_name, TOPIC_ARN = var.topic_arn
    }
  }
  depends_on = [aws_iam_role_policy.logging, aws_iam_role_policy.producer, aws_iam_role_policy.consumer]
}
resource "aws_lambda_event_source_mapping" "consumer" {
  event_source_arn                   = aws_kinesis_stream.events.arn
  function_name                      = aws_lambda_function.function["consumer"].arn
  starting_position                  = "TRIM_HORIZON"
  batch_size                         = 20
  maximum_batching_window_in_seconds = 5
  maximum_retry_attempts             = 3
  maximum_record_age_in_seconds      = 3600
  bisect_batch_on_function_error     = true
  function_response_types            = ["ReportBatchItemFailures"]
  destination_config {
    on_failure { destination_arn = aws_sqs_queue.failed_batches.arn }
  }
  depends_on = [aws_iam_role_policy.consumer]
}
resource "aws_cloudwatch_event_rule" "producer" {
  name                = "${var.project_name}-stream-schedule"
  schedule_expression = "rate(1 minute)"
  state               = var.enable_schedule ? "ENABLED" : "DISABLED"
}
resource "aws_lambda_permission" "producer" {
  statement_id  = "EventBridgeProducer"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.function["producer"].function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.producer.arn
}
resource "aws_cloudwatch_event_target" "producer" {
  rule  = aws_cloudwatch_event_rule.producer.name
  arn   = aws_lambda_function.function["producer"].arn
  input = "{}"
  retry_policy {
    maximum_event_age_in_seconds = 60
    maximum_retry_attempts       = 0
  }
  depends_on = [aws_lambda_permission.producer]
}
output "stream_name" { value = aws_kinesis_stream.events.name }
output "producer_name" { value = aws_lambda_function.function["producer"].function_name }
resource "aws_glue_catalog_database" "streaming" {
  name = "terminal360_itc_streaming"
}
resource "aws_glue_catalog_table" "events" {
  name          = "events"
  database_name = aws_glue_catalog_database.streaming.name
  table_type    = "EXTERNAL_TABLE"
  parameters    = { classification = "json", EXTERNAL = "TRUE" }
  storage_descriptor {
    location      = "s3://${var.bucket_name}/streaming/events/"
    input_format  = "org.apache.hadoop.mapred.TextInputFormat"
    output_format = "org.apache.hadoop.hive.ql.io.HiveIgnoreKeyTextOutputFormat"
    ser_de_info {
      serialization_library = "org.openx.data.jsonserde.JsonSerDe"
    }
    dynamic "columns" {
      for_each = {
        schema_version  = "int", event_id = "string", terminal = "string", event_type = "string",
        event_timestamp = "string", data_source = "string", is_synthetic = "boolean", movement = "string",
        mass_mt         = "double", tank_id = "string", capacity_m3 = "double", occupied_m3 = "double", energy_kwh = "double"
      }
      content {
        name = columns.key
        type = columns.value
      }
    }
  }
}
resource "aws_athena_workgroup" "streaming" {
  name = "${var.project_name}-streaming"
  configuration {
    enforce_workgroup_configuration = true
    bytes_scanned_cutoff_per_query  = 1048576000
    result_configuration {
      output_location = "s3://${var.bucket_name}/athena-results/streaming/"
      encryption_configuration { encryption_option = "SSE_S3" }
    }
  }
}
resource "aws_cloudwatch_metric_alarm" "failed_batches" {
  alarm_name          = "${var.project_name}-stream-failed-batches"
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateNumberOfMessagesVisible"
  dimensions          = { QueueName = aws_sqs_queue.failed_batches.name }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [var.topic_arn]
}
