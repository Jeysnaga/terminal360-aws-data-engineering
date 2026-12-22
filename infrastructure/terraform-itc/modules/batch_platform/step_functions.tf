locals {
  terminal360_batch_jobs = {
    bronze = aws_glue_job.incremental_ingestion.name
    silver = aws_glue_job.silver_transformation.name
    gold   = aws_glue_job.gold_transformation.name
  }

  batch_state_machine_name = "${var.project_name}-batch-pipeline"
}

resource "aws_iam_role" "pipeline_orchestration" {
  name = "${var.project_name}-step-functions-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Service = "states.amazonaws.com"
      }
      Action = "sts:AssumeRole"
      Condition = {
        StringEquals = {
          "aws:SourceAccount" = data.aws_caller_identity.current.account_id
        }
        ArnEquals = {
          "aws:SourceArn" = "arn:aws:states:${var.region}:${data.aws_caller_identity.current.account_id}:stateMachine:${local.batch_state_machine_name}"
        }
      }
    }]
  })
}

resource "aws_iam_role_policy" "pipeline_orchestration" {
  name = "${var.project_name}-step-functions-policy"
  role = aws_iam_role.pipeline_orchestration.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "glue:StartJobRun",
        "glue:GetJobRun",
        "glue:GetJobRuns",
        "glue:BatchStopJobRun"
      ]
      Resource = [
        for job_name in values(local.terminal360_batch_jobs) :
        "arn:aws:glue:${var.region}:${data.aws_caller_identity.current.account_id}:job/${job_name}"
      ]
    }]
  })
}

locals {
  pipeline_glue_retry = [{
    ErrorEquals = [
      "Glue.ThrottlingException",
      "Glue.TooManyRequestsException",
      "Glue.InternalServiceException"
    ]
    IntervalSeconds = 10
    MaxAttempts     = 2
    BackoffRate     = 2
    JitterStrategy  = "FULL"
  }]
}

resource "aws_sfn_state_machine" "terminal360_batch" {
  name     = local.batch_state_machine_name
  role_arn = aws_iam_role.pipeline_orchestration.arn
  type     = "STANDARD"

  definition = jsonencode({
    Comment        = "Terminal360 resilient Medallion batch pipeline"
    StartAt        = "AcquirePipelineLock"
    TimeoutSeconds = 7200

    States = merge(local.pipeline_lock_states, local.warehouse_states, {
      CheckResilienceTest = {
        Type = "Choice"

        Choices = [{
          And = [
            {
              Variable  = "$.test_failure"
              IsPresent = true
            },
            {
              Variable      = "$.test_failure"
              BooleanEquals = true
            }
          ]
          Next = "ControlledFailureProbe"
        }]

        Default = "IncrementalBronze"
      }

      ControlledFailureProbe = {
        Type           = "Task"
        Resource       = "arn:aws:states:::aws-sdk:glue:getJobRun"
        TimeoutSeconds = 30

        Parameters = {
          JobName = local.terminal360_batch_jobs.bronze
          RunId   = "jr_0000000000000000000000000000000000000000000000000000000000000000"
        }

        Catch = [{
          ErrorEquals = ["States.ALL"]
          ResultPath  = "$.failure"
          Next        = "BronzeFailed"
        }]

        Next = "UnexpectedProbeSuccess"
      }

      UnexpectedProbeSuccess = {
        Type  = "Fail"
        Error = "Terminal360.UnexpectedTestResult"
        Cause = "Controlled failure probe unexpectedly succeeded."
      }

      IncrementalBronze = {
        Type           = "Task"
        Resource       = "arn:aws:states:::glue:startJobRun.sync"
        TimeoutSeconds = 1200

        Parameters = {
          JobName = local.terminal360_batch_jobs.bronze
        }

        Retry = local.pipeline_glue_retry

        Catch = [{
          ErrorEquals = ["States.ALL"]
          ResultPath  = "$.failure"
          Next        = "BronzeFailed"
        }]

        ResultPath = "$.bronze"
        Next       = "SilverTransformation"
      }

      SilverTransformation = {
        Type           = "Task"
        Resource       = "arn:aws:states:::glue:startJobRun.sync"
        TimeoutSeconds = 1200

        Parameters = {
          JobName = local.terminal360_batch_jobs.silver
        }

        Retry = local.pipeline_glue_retry

        Catch = [{
          ErrorEquals = ["States.ALL"]
          ResultPath  = "$.failure"
          Next        = "SilverFailed"
        }]

        ResultPath = "$.silver"
        Next       = "GoldTransformation"
      }

      GoldTransformation = {
        Type           = "Task"
        Resource       = "arn:aws:states:::glue:startJobRun.sync"
        TimeoutSeconds = 1200

        Parameters = {
          JobName = local.terminal360_batch_jobs.gold
        }

        Retry = local.pipeline_glue_retry

        Catch = [{
          ErrorEquals = ["States.ALL"]
          ResultPath  = "$.failure"
          Next        = "GoldFailed"
        }]

        ResultPath = "$.gold"
        Next       = "PrepareWarehouseManifests"
      }

      BronzeFailed = {
        Type  = "Fail"
        Error = "Terminal360.BronzeFailed"
        Cause = "Incremental Bronze ingestion failed. Review execution history."
      }

      SilverFailed = {
        Type  = "Fail"
        Error = "Terminal360.SilverFailed"
        Cause = "Silver transformation or data quality validation failed."
      }

      GoldFailed = {
        Type  = "Fail"
        Error = "Terminal360.GoldFailed"
        Cause = "Gold KPI transformation failed."
      }

      PipelineSucceeded = {
        Type = "Succeed"
      }
    })
  })

  depends_on = [
    aws_iam_role_policy.pipeline_orchestration,
    aws_iam_role_policy.warehouse_orchestration,
    aws_iam_role_policy.pipeline_lock
  ]
}

output "batch_state_machine_arn" {
  value = aws_sfn_state_machine.terminal360_batch.arn
}


