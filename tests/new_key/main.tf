# Stands for a key whose ARN is not known at plan time: the same run creates it, or an earlier destroy deleted it.
resource "terraform_data" "key" {
  input = "arn:aws:kms:us-east-1:111122223333:key/disks"
}

module "artie" {
  source = "../.."

  cluster_name             = "artie-acme"
  kubernetes_version       = "1.34"
  subnet_ids               = ["subnet-a", "subnet-b"]
  load_balancer_subnet_ids = ["subnet-c", "subnet-d"]
  artie_principal_arn      = "arn:aws:iam::444455556666:user/artie"
  external_id              = "0123456789abcdef"
  artie_cidrs              = ["192.0.2.1/32"]
  ebs_kms_key_arn          = terraform_data.key.output
  use_ebs_kms_key          = true
}
