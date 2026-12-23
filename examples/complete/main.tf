# Copy this file, edit it, then follow the README of the module.

terraform {
  required_version = ">= 1.5"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # Recommended: keep the Terraform state in your own S3 bucket.
  # backend "s3" {
  #   bucket = "your-terraform-state-bucket"
  #   key    = "artie-byoc"
  #   region = "us-east-1" # set the same region as the provider
  # }
}

provider "aws" {
  region = "us-east-1"
}

module "artie" {
  source  = "artie-labs/artie-byoc/aws"
  version = "1.2.1"

  # You fill in these.
  cluster_name             = "CLUSTER_NAME" # for example artie-yourcompany; it must be unique across AWS
  subnet_ids               = ["PRIVATE_SUBNET_1", "PRIVATE_SUBNET_2"]
  load_balancer_subnet_ids = ["PUBLIC_SUBNET_1", "PUBLIC_SUBNET_2"]

  # Artie gives you these. Paste them without changes.
  kubernetes_version  = "FROM_ARTIE"
  artie_principal_arn = "FROM_ARTIE"
  external_id         = "FROM_ARTIE"
  artie_cidrs         = ["FROM_ARTIE"]

  # Set to false if this account already has the role AWSServiceRoleForAmazonEKSNodegroup.
  create_nodegroup_service_linked_role = true

  # Artie gives you a claim check bucket name when it turns on claim check.
  claim_check_buckets = []

  # Set to false to create the nodegroup yourself.
  artie_can_create_nodegroups = true

  # Set to true to let Artie create PrivateLink endpoints to your databases.
  enable_privatelink = false

  # Set to true if you use Redshift as a destination. Artie gives you the ID.
  enable_redshift_staging = false
  # redshift_staging_id = "FROM_ARTIE"

  # Optional: ECR repositories in this account that keep copies of Artie's images.
  # image_repositories = ["artie/reader"]

  # Optional: your own KMS key for disks.
  # ebs_kms_key_arn = "arn:aws:kms:..."
  # use_ebs_kms_key = true # only if this Terraform also creates the key
}

output "send_to_artie" {
  value = module.artie.send_to_artie
}
