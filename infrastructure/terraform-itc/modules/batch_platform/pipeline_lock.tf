resource "aws_dynamodb_table" "pipeline_lock" {
  name         = "${var.project_name}-pipeline-lock"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "lock_name"

  attribute {
    name = "lock_name"
    type = "S"
  }
}

resource "aws_iam_role_policy" "pipeline_lock" {
  name = "${var.project_name}-pipeline-lock-policy"
  role = aws_iam_role.pipeline_orchestration.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["dynamodb:PutItem", "dynamodb:DeleteItem"]
      Resource = aws_dynamodb_table.pipeline_lock.arn
    }]
  })
}

locals {
  pipeline_lock_states = {
    AcquirePipelineLock = {
      Type           = "Task"
      Resource       = "arn:aws:states:::dynamodb:putItem"
      TimeoutSeconds = 30

      Parameters = {
        TableName = aws_dynamodb_table.pipeline_lock.name
        Item = {
          lock_name  = { S = "terminal360-batch" }
          owner      = { "S.$" = "$$.Execution.Id" }
          started_at = { "S.$" = "$$.Execution.StartTime" }
        }

        ConditionExpression = "attribute_not_exists(lock_name) OR #owner = :owner"

        ExpressionAttributeNames = {
          "#owner" = "owner"
        }

        ExpressionAttributeValues = {
          ":owner" = { "S.$" = "$$.Execution.Id" }
        }
      }

      Catch = [
        {
          ErrorEquals = ["DynamoDB.ConditionalCheckFailedException"]
          ResultPath  = "$.lock_failure"
          Next        = "PipelineAlreadyRunning"
        },
        {
          ErrorEquals = ["States.ALL"]
          ResultPath  = "$.lock_failure"
          Next        = "PipelineLockFailed"
        }
      ]

      ResultPath = null
      Next       = "SelectPipelineMode"
    }

    ReleasePipelineLock = {
      Type           = "Task"
      Resource       = "arn:aws:states:::dynamodb:deleteItem"
      TimeoutSeconds = 30

      Parameters = {
        TableName = aws_dynamodb_table.pipeline_lock.name
        Key = {
          lock_name = { S = "terminal360-batch" }
        }

        ConditionExpression = "attribute_not_exists(lock_name) OR #owner = :owner"

        ExpressionAttributeNames = {
          "#owner" = "owner"
        }

        ExpressionAttributeValues = {
          ":owner" = { "S.$" = "$$.Execution.Id" }
        }
      }

      Catch = [{
        ErrorEquals = ["States.ALL"]
        ResultPath  = "$.lock_failure"
        Next        = "PipelineLockFailed"
      }]

      ResultPath = null
      Next       = "PipelineSucceeded"
    }

    PipelineAlreadyRunning = {
      Type  = "Fail"
      Error = "Terminal360.ConcurrentExecution"
      Cause = "Another execution owns the pipeline lock."
    }

    PipelineLockFailed = {
      Type  = "Fail"
      Error = "Terminal360.LockFailure"
      Cause = "Pipeline lock operation failed."
    }
  }
}
