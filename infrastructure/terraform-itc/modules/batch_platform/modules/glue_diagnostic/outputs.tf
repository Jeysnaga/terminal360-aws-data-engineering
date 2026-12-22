output "job_name" {
  description = "Glue diagnostic job name"
  value       = aws_glue_job.diagnostic.name
}

output "job_arn" {
  description = "Glue diagnostic job ARN"
  value       = aws_glue_job.diagnostic.arn
}

output "script_s3_uri" {
  description = "S3 location of the diagnostic script"
  value       = "s3://${var.bucket_name}/${aws_s3_object.diagnostic_script.key}"
}
