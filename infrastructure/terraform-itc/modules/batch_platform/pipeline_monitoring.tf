resource "aws_sns_topic" "pipeline_notifications" {
  name = "${var.project_name}-pipeline-notifications"
}

resource "aws_cloudwatch_event_rule" "batch_execution_status" {
  name        = "${var.project_name}-execution-status"
  description = "Monitor Terminal360 batch pipeline outcomes"

  event_pattern = jsonencode({
    source        = ["aws.states"]
    "detail-type" = ["Step Functions Execution Status Change"]

    detail = {
      stateMachineArn = [
        aws_sfn_state_machine.terminal360_batch.arn
      ]

      status = [
        "SUCCEEDED",
        "FAILED",
        "TIMED_OUT",
        "ABORTED"
      ]
    }
  })
}

resource "aws_sns_topic_policy" "pipeline_events" {
  arn = aws_sns_topic.pipeline_notifications.arn

  policy = jsonencode({
    Version = "2012-10-17"
    Id      = "Terminal360ITCTopicPolicy"

    Statement = [
      {
        Sid    = "AccountTopicAdministration"
        Effect = "Allow"

        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }

        Action = [
          "sns:Subscribe",
          "sns:ListSubscriptionsByTopic",
          "sns:DeleteTopic",
          "sns:GetTopicAttributes",
          "sns:Publish",
          "sns:RemovePermission",
          "sns:AddPermission",
          "sns:SetTopicAttributes"
        ]

        Resource = aws_sns_topic.pipeline_notifications.arn
      },
      {
        Sid    = "AllowEventBridgePublish"
        Effect = "Allow"

        Principal = {
          Service = "events.amazonaws.com"
        }

        Action   = "sns:Publish"
        Resource = aws_sns_topic.pipeline_notifications.arn
      }
    ]
  })
}

resource "aws_sqs_queue" "notification_dlq" {
  name                      = "${var.project_name}-notification-dlq"
  message_retention_seconds = 1209600
  sqs_managed_sse_enabled   = true
}

resource "aws_sqs_queue_policy" "notification_dlq" {
  queue_url = aws_sqs_queue.notification_dlq.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Service = "events.amazonaws.com"
      }
      Action   = "sqs:SendMessage"
      Resource = aws_sqs_queue.notification_dlq.arn

      Condition = {
        ArnEquals = {
          "aws:SourceArn" = aws_cloudwatch_event_rule.batch_execution_status.arn
        }
      }
    }]
  })
}

resource "aws_cloudwatch_event_target" "pipeline_notification" {
  rule      = aws_cloudwatch_event_rule.batch_execution_status.name
  target_id = "Terminal360PipelineSNS"
  arn       = aws_sns_topic.pipeline_notifications.arn

  input_transformer {
    input_paths = {
      status    = "$.detail.status"
      execution = "$.detail.executionArn"
    }

    input_template = "\"Terminal360 pipeline status: <status>. Execution: <execution>.\""
  }

  retry_policy {
    maximum_event_age_in_seconds = 3600
    maximum_retry_attempts       = 3
  }

  dead_letter_config {
    arn = aws_sqs_queue.notification_dlq.arn
  }

  depends_on = [
    aws_sns_topic_policy.pipeline_events,
    aws_sqs_queue_policy.notification_dlq
  ]
}

output "pipeline_notification_topic_arn" {
  value = aws_sns_topic.pipeline_notifications.arn
}


