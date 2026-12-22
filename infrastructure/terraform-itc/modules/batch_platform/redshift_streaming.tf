# Only the streaming Silver prefix; no new access to other Silver business data.
resource "aws_iam_role_policy" "redshift_streaming_access" {
  name = "${var.project_name}-redshift-streaming-policy"
  role = aws_iam_role.redshift.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:GetBucketLocation"]
        Resource = module.s3.bucket_arn
      },
      {
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = module.s3.bucket_arn
        Condition = {
          StringLike = {
            "s3:prefix" = ["silver/streaming/events", "silver/streaming/events/*"]
          }
        }
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject"]
        Resource = "${module.s3.bucket_arn}/silver/streaming/events/*"
      }
    ]
  })
}
