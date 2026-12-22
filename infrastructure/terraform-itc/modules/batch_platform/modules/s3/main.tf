# Create S3 bucket
resource "aws_s3_bucket" "data_lake" {
  bucket        = var.bucket_name
  force_destroy = false
}

# Enable versioning
resource "aws_s3_bucket_versioning" "data_lake" {
  bucket = aws_s3_bucket.data_lake.id

  versioning_configuration {
    status = "Enabled"
  }
}

# Enable server-side encryption
resource "aws_s3_bucket_server_side_encryption_configuration" "data_lake" {
  bucket = aws_s3_bucket.data_lake.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Block public access
resource "aws_s3_bucket_public_access_block" "data_lake" {
  bucket = aws_s3_bucket.data_lake.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Create data lake prefixes
resource "aws_s3_object" "folders" {
  for_each = toset([
    "bronze/",
    "silver/",
    "gold/",
    "quarantine/",
    "scripts/",
    "temp/",
    "audit/",
    "athena-results/"
  ])

  bucket  = aws_s3_bucket.data_lake.id
  key     = each.value
  content = ""

  depends_on = [
    aws_s3_bucket_versioning.data_lake,
    aws_s3_bucket_server_side_encryption_configuration.data_lake,
    aws_s3_bucket_public_access_block.data_lake
  ]
}