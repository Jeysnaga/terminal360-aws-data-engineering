output "deployment" {
  value = {
    bucket                     = module.batch_platform.bucket_name
    rds_identifier             = module.batch_platform.rds_identifier
    bootstrap_job              = module.batch_platform.bootstrap_job_name
    full_job                   = module.batch_platform.full_job_name
    watermark_job              = module.batch_platform.watermark_job_name
    jdbc_job                   = module.batch_platform.jdbc_job_name
    state_machine_arn          = module.batch_platform.batch_state_machine_arn
    redshift_namespace         = module.batch_platform.redshift_namespace
    workgroup                  = module.batch_platform.redshift_workgroup_name
    database                   = module.batch_platform.redshift_database_name
    pipeline_topic_arn         = module.batch_platform.pipeline_notification_topic_arn
    redshift_copy_role_arn     = module.batch_platform.redshift_copy_role_arn
    warehouse_loader_role_name = module.batch_platform.warehouse_loader_role_name
    stream_name                = try(module.streaming[0].stream_name, null)
    producer_name              = try(module.streaming[0].producer_name, null)
    quicksight_source_arn      = try(module.quicksight[0].data_source_arn, null)
  }
}
