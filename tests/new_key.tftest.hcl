# A key ARN that is not known at plan time must not stop the plan. These tests use no AWS account.

provider "aws" {
  region                      = "us-east-1"
  access_key                  = "fake"
  secret_key                  = "fake"
  skip_credentials_validation = true
  skip_metadata_api_check     = true
  skip_requesting_account_id  = true
}

override_data {
  target = module.artie.data.aws_caller_identity.current
  values = { account_id = "111122223333" }
}

override_data {
  target = module.artie.data.aws_kms_key.efs
  values = { arn = "arn:aws:kms:us-east-1:111122223333:key/efs" }
}

override_data {
  target = module.artie.data.aws_subnet.private[0]
  values = { availability_zone = "us-east-1a" }
}

override_data {
  target = module.artie.data.aws_subnet.private[1]
  values = { availability_zone = "us-east-1b" }
}

run "plans_with_a_key_that_does_not_exist_yet" {
  command = plan

  module {
    source = "./tests/new_key"
  }

  # A run with its own module gets the fake provider above only when it is passed explicitly.
  providers = {
    aws = aws
  }
}
