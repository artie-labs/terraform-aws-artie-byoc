# Artie's Terraform state. The customer owns the bucket.

resource "aws_s3_bucket" "state" {
  bucket        = "artie-tf-state-${var.cluster_name}"
  force_destroy = var.force_destroy_state_bucket
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
