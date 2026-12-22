# Additive streaming permissions; preserve the original streaming and quarantine paths.
resource "aws_iam_role_policy" "consumer_medallion" {
  name = "${var.project_name}-stream-medallion"
  role = aws_iam_role.function["consumer"].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["s3:PutObject"]
      Resource = ["${var.bucket_arn}/bronze/streaming/*", "${var.bucket_arn}/silver/streaming/*"]
    }]
  })
}

resource "aws_glue_catalog_table" "silver_events" {
  name          = "silver_events"
  database_name = aws_glue_catalog_database.streaming.name
  table_type    = "EXTERNAL_TABLE"
  parameters    = { classification = "json", EXTERNAL = "TRUE" }

  storage_descriptor {
    location      = "s3://${var.bucket_name}/silver/streaming/events/"
    input_format  = "org.apache.hadoop.mapred.TextInputFormat"
    output_format = "org.apache.hadoop.hive.ql.io.HiveIgnoreKeyTextOutputFormat"
    ser_de_info {
      serialization_library = "org.openx.data.jsonserde.JsonSerDe"
    }
    dynamic "columns" {
      for_each = {
        schema_version     = "int", event_id = "string", terminal = "string",
        event_type         = "string", event_timestamp = "string", data_source = "string",
        is_synthetic       = "boolean", movement = "string", mass_mt = "double",
        tank_id            = "string", capacity_m3 = "double", occupied_m3 = "double",
        energy_kwh         = "double", occupancy_pct = "double", occupancy_status = "string",
        temperature_c      = "double", target_temperature_c = "double",
        min_temperature_c  = "double", max_temperature_c = "double",
        temperature_status = "string"
      }
      content {
        name = columns.key
        type = columns.value
      }
    }
  }
}
