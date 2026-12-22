module "batch_platform" {
  source                      = "./modules/batch_platform"
  project_name                = var.project_name
  region                      = var.region
  pipeline_notification_email = var.pipeline_notification_email
  enable_source_bootstrap     = var.enable_source_bootstrap
  redshift_monthly_rpu_hours  = var.redshift_monthly_rpu_hours
}
module "streaming" {
  count           = var.enable_streaming ? 1 : 0
  source          = "./modules/streaming"
  project_name    = var.project_name
  bucket_arn      = module.batch_platform.bucket_arn
  bucket_name     = module.batch_platform.bucket_name
  topic_arn       = module.batch_platform.pipeline_notification_topic_arn
  enable_schedule = var.enable_stream_schedule
}
module "batch_schedule" {
  source            = "./modules/schedule"
  project_name      = var.project_name
  state_machine_arn = module.batch_platform.batch_state_machine_arn
  enabled           = var.enable_batch_schedule
}
module "quicksight" {
  count                      = var.enable_quicksight ? 1 : 0
  source                     = "./modules/quicksight"
  project_name               = var.project_name
  vpc_id                     = module.batch_platform.vpc_id
  subnet_ids                 = module.batch_platform.private_subnet_ids
  redshift_security_group_id = module.batch_platform.redshift_security_group_id
  redshift_address           = module.batch_platform.redshift_address
  redshift_database          = module.batch_platform.redshift_database_name
  secret_arn                 = var.quicksight_secret_arn
  principal_arn              = var.quicksight_principal_arn
}
