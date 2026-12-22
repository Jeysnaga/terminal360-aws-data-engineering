variable "project_name" { type = string }
variable "state_machine_arn" { type = string }
variable "enabled" { type = bool }
resource "aws_cloudwatch_event_rule" "batch" {
  name                = "${var.project_name}-batch-schedule"
  schedule_expression = "rate(1 hour)"
  state               = var.enabled ? "ENABLED" : "DISABLED"
}
resource "aws_iam_role" "batch" {
  name               = "${var.project_name}-batch-schedule-role"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "events.amazonaws.com" } }] })
}
resource "aws_iam_role_policy" "batch" {
  role   = aws_iam_role.batch.name
  policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Action = "states:StartExecution", Resource = var.state_machine_arn }] })
}
resource "aws_cloudwatch_event_target" "batch" {
  rule     = aws_cloudwatch_event_rule.batch.name
  arn      = var.state_machine_arn
  role_arn = aws_iam_role.batch.arn
  input    = "{}"
  retry_policy {
    maximum_event_age_in_seconds = 300
    maximum_retry_attempts       = 1
  }
  depends_on = [aws_iam_role_policy.batch]
}
