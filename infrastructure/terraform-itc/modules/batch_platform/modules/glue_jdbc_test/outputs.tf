output "job_name" {
  value = aws_glue_job.jdbc_test.name
}

output "job_arn" {
  value = aws_glue_job.jdbc_test.arn
}
