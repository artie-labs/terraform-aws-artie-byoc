# Off by default. Redshift loads files from S3, so Transfer pods write them to this bucket first. Transfer sends this
# role's temporary credentials to Redshift, so the role can do nothing but read and write these files.

locals {
  redshift_staging_bucket = "artie-rs-${var.cluster_name}-${local.region}"
}

resource "aws_s3_bucket" "redshift_staging" {
  count = var.enable_redshift_staging ? 1 : 0

  bucket = local.redshift_staging_bucket
  # Only temporary files, which the rule below deletes after 7 days.
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "redshift_staging" {
  count = var.enable_redshift_staging ? 1 : 0

  bucket                  = aws_s3_bucket.redshift_staging[0].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Transfer does not delete a file after Redshift loads it.
resource "aws_s3_bucket_lifecycle_configuration" "redshift_staging" {
  count = var.enable_redshift_staging ? 1 : 0

  bucket = aws_s3_bucket.redshift_staging[0].id

  rule {
    id     = "expire-staged-files"
    status = "Enabled"

    filter {}

    expiration {
      days = 7
    }

    # Parts of a failed large upload are not files yet, so the rule above does not delete them.
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

data "aws_iam_policy_document" "redshift_staging_trust" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "AWS"
      identifiers = [var.artie_principal_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "sts:ExternalId"
      values   = [var.redshift_staging_id]
    }
  }
}

resource "aws_iam_role" "redshift_staging" {
  count = var.enable_redshift_staging ? 1 : 0

  name               = "${var.cluster_name}-redshift-staging"
  assume_role_policy = data.aws_iam_policy_document.redshift_staging_trust.json

  lifecycle {
    # Pods hold this external ID, so it must not open the deploy role.
    precondition {
      condition     = length(var.redshift_staging_id) >= 16 && var.redshift_staging_id != var.external_id
      error_message = "redshift_staging_id must have at least 16 characters and must be different from external_id."
    }
  }
}

data "aws_iam_policy_document" "redshift_staging" {
  statement {
    actions   = ["s3:ListBucket"]
    resources = ["arn:aws:s3:::${local.redshift_staging_bucket}"]
  }

  statement {
    actions   = ["s3:GetObject", "s3:PutObject"]
    resources = ["arn:aws:s3:::${local.redshift_staging_bucket}/*"]
  }
}

resource "aws_iam_role_policy" "redshift_staging" {
  count = var.enable_redshift_staging ? 1 : 0

  name   = "redshift-staging"
  role   = aws_iam_role.redshift_staging[0].id
  policy = data.aws_iam_policy_document.redshift_staging.json
}
