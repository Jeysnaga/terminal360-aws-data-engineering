resource "aws_iam_role_policy" "warehouse_orchestration" {
  name = "${var.project_name}-warehouse-orchestration-policy"
  role = aws_iam_role.pipeline_orchestration.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = ["lambda:InvokeFunction"]
      Resource = [
        aws_lambda_function.warehouse_manifest.arn,
        aws_lambda_function.warehouse_loader.arn
      ]
    }]
  })
}

locals {

  warehouse_lambda_retry = [{
    ErrorEquals = [
      "Lambda.ServiceException",
      "Lambda.AWSLambdaException",
      "Lambda.SdkClientException",
      "Lambda.TooManyRequestsException"
    ]
    IntervalSeconds = 5
    MaxAttempts     = 2
    BackoffRate     = 2
    JitterStrategy  = "FULL"
  }]

  warehouse_failure_catch = [{
    ErrorEquals = ["States.ALL"]
    ResultPath  = "$.failure"
    Next        = "WarehouseFailed"
  }]

  warehouse_states = {

    SelectPipelineMode = {
      Type = "Choice"

      Choices = [{
        And = [
          {
            Variable  = "$.warehouse_only"
            IsPresent = true
          },
          {
            Variable      = "$.warehouse_only"
            BooleanEquals = true
          }
        ]
        Next = "PrepareWarehouseManifests"
      }]

      Default = "CheckResilienceTest"
    }

    PrepareWarehouseManifests = {
      Type           = "Task"
      Resource       = "arn:aws:states:::lambda:invoke"
      TimeoutSeconds = 90

      Parameters = {
        FunctionName = aws_lambda_function.warehouse_manifest.arn
        Payload      = {}
      }

      Retry      = local.warehouse_lambda_retry
      Catch      = local.warehouse_failure_catch
      ResultPath = "$.warehouse_manifest"
      Next       = "SubmitWarehouseMerge"
    }

    SubmitWarehouseMerge = {
      Type           = "Task"
      Resource       = "arn:aws:states:::lambda:invoke"
      TimeoutSeconds = 90

      Parameters = {
        FunctionName = aws_lambda_function.warehouse_loader.arn

        Payload = {
          operation      = "start"
          "request_id.$" = "$$.Execution.Id"
          "manifest.$"   = "$.warehouse_manifest.Payload"
        }
      }

      Retry      = local.warehouse_lambda_retry
      Catch      = local.warehouse_failure_catch
      ResultPath = "$.warehouse_submission"
      Next       = "InitializeWarehousePolling"
    }

    InitializeWarehousePolling = {
      Type = "Pass"

      Result = {
        attempt = 0
      }

      ResultPath = "$.warehouse_poll"
      Next       = "WaitForWarehouse"
    }

    WaitForWarehouse = {
      Type    = "Wait"
      Seconds = 15
      Next    = "CheckWarehouseStatus"
    }

    CheckWarehouseStatus = {
      Type           = "Task"
      Resource       = "arn:aws:states:::lambda:invoke"
      TimeoutSeconds = 90

      Parameters = {
        FunctionName = aws_lambda_function.warehouse_loader.arn

        Payload = {
          operation        = "check"
          "statement_id.$" = "$.warehouse_submission.Payload.statement_id"
        }
      }

      Retry = local.warehouse_lambda_retry

      Catch = [{
        ErrorEquals = ["States.ALL"]
        ResultPath  = "$.failure"
        Next        = "CancelWarehouseMerge"
      }]

      ResultPath = "$.warehouse_status"
      Next       = "EvaluateWarehouseStatus"
    }

    EvaluateWarehouseStatus = {
      Type = "Choice"

      Choices = [
        {
          Variable     = "$.warehouse_status.Payload.status"
          StringEquals = "FINISHED"
          Next         = "ReleasePipelineLock"
        },
        {
          Variable     = "$.warehouse_status.Payload.status"
          StringEquals = "FAILED"
          Next         = "WarehouseFailed"
        },
        {
          Variable     = "$.warehouse_status.Payload.status"
          StringEquals = "ABORTED"
          Next         = "WarehouseFailed"
        }
      ]

      Default = "IncrementWarehousePolling"
    }

    IncrementWarehousePolling = {
      Type = "Pass"

      Parameters = {
        "attempt.$" = "States.MathAdd($.warehouse_poll.attempt, 1)"
      }

      ResultPath = "$.warehouse_poll"
      Next       = "CheckWarehousePollingLimit"
    }

    CheckWarehousePollingLimit = {
      Type = "Choice"

      Choices = [{
        Variable                 = "$.warehouse_poll.attempt"
        NumericGreaterThanEquals = 40
        Next                     = "CancelWarehouseMerge"
      }]

      Default = "WaitForWarehouse"
    }

    CancelWarehouseMerge = {
      Type           = "Task"
      Resource       = "arn:aws:states:::lambda:invoke"
      TimeoutSeconds = 90

      Parameters = {
        FunctionName = aws_lambda_function.warehouse_loader.arn

        Payload = {
          operation        = "cancel"
          "statement_id.$" = "$.warehouse_submission.Payload.statement_id"
        }
      }

      Retry      = local.warehouse_lambda_retry
      Catch      = local.warehouse_failure_catch
      ResultPath = "$.warehouse_cancellation"
      Next       = "WarehouseFailed"
    }

    WarehouseFailed = {
      Type  = "Fail"
      Error = "Terminal360.WarehouseFailed"
      Cause = "Redshift warehouse loading or reconciliation failed. Review execution history and statement status."
    }
  }
}
