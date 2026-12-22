variable "pipeline_notification_email" {
  description = "Email address for Terminal360 pipeline notifications"
  type        = string
  sensitive   = true
  default     = null
}

resource "aws_sns_topic_subscription" "pipeline_email" {
  count     = nonsensitive(var.pipeline_notification_email == null) ? 0 : 1
  topic_arn = aws_sns_topic.pipeline_notifications.arn
  protocol  = "email"
  endpoint  = var.pipeline_notification_email
}
