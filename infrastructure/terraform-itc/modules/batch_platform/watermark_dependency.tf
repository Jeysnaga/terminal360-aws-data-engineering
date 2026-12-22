locals {
  psycopg2_wheel = "psycopg2_binary-2.9.10-cp39-cp39-manylinux_2_17_x86_64.manylinux2014_x86_64.whl"
}

resource "aws_s3_object" "watermark_psycopg2_wheel" {
  bucket      = module.s3.bucket_name
  key         = "scripts/dependencies/${local.psycopg2_wheel}"
  source      = "${path.root}/../../vendor/wheels/${local.psycopg2_wheel}"
  source_hash = filemd5("${path.root}/../../vendor/wheels/${local.psycopg2_wheel}")
}
