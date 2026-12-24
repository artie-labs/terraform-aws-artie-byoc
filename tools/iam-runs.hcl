# Each run changes one feature of the offline example in tests/permissions.tftest.hcl.
run "defaults" {
  command = apply
}

run "customer_nodes" {
  command = apply
  variables { artie_can_create_nodegroups = false }
}

run "privatelink" {
  command = apply
  variables { enable_privatelink = true }
}

run "redshift" {
  command = apply
  variables {
    enable_redshift_staging = true
    redshift_staging_id     = "fedcba9876543210"
  }
}

run "disks" {
  command = apply
  variables { ebs_kms_key_arn = "arn:aws:kms:us-east-1:111122223333:key/disks" }
}

run "images" {
  command = apply
  variables { image_repositories = ["artie/*", "mirror/reader"] }
}

run "claim_check" {
  command = apply
  variables { claim_check_buckets = ["artie-cc-example-us-east-1"] }
}

run "node_ssm" {
  command = apply
  variables { enable_node_ssm = true }
}
