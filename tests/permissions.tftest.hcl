# These tests use no AWS account. The provider has fake keys, and every resource and AWS lookup is replaced below, so
# apply creates nothing. The policy documents are real: the provider builds them locally.
# When you add a resource to the module, add an override_resource for it here.

provider "aws" {
  region                      = "us-east-1"
  access_key                  = "fake"
  secret_key                  = "fake"
  skip_credentials_validation = true
  skip_metadata_api_check     = true
  skip_requesting_account_id  = true
}

variables {
  cluster_name             = "artie-acme"
  kubernetes_version       = "1.34"
  subnet_ids               = ["subnet-a", "subnet-b"]
  load_balancer_subnet_ids = ["subnet-c", "subnet-d"]
  artie_principal_arn      = "arn:aws:iam::444455556666:user/artie"
  external_id              = "0123456789abcdef"
  artie_cidrs              = ["192.0.2.1/32"]
}

override_data {
  target = data.aws_caller_identity.current
  values = { account_id = "111122223333" }
}

override_data {
  target = data.aws_kms_key.efs
  values = { arn = "arn:aws:kms:us-east-1:111122223333:key/efs" }
}

override_data {
  target = data.aws_subnet.private[0]
  values = { availability_zone = "us-east-1a" }
}

override_data {
  target = data.aws_subnet.private[1]
  values = { availability_zone = "us-east-1b" }
}

override_resource {
  target = aws_eks_cluster.cluster
  values = {
    identity   = [{ oidc = [{ issuer = "https://oidc.example/id/X" }] }]
    vpc_config = { cluster_security_group_id = "sg-cluster", vpc_id = "vpc-1" }
  }
}

override_resource {
  target = aws_iam_openid_connect_provider.cluster
  values = { arn = "arn:aws:iam::111122223333:oidc-provider/oidc.example/id/X" }
}

override_resource {
  target = aws_ec2_tag.cluster_subnets
}

override_resource {
  target = aws_ec2_tag.load_balancer_subnets
}

override_resource {
  target = aws_ec2_tag.internal_load_balancer_subnets
}

override_resource {
  target = aws_ec2_tag.karpenter_discovery
}

override_resource {
  target = aws_eks_access_entry.artie
}

override_resource {
  target = aws_eks_access_policy_association.artie
}

override_resource {
  target = aws_eks_access_entry.karpenter_node
}

override_resource {
  target = aws_efs_file_system.artie
  values = { arn = "arn:aws:elasticfilesystem:us-east-1:111122223333:file-system/fs-1" }
}

override_resource {
  target = aws_efs_mount_target.artie
}

override_resource {
  target = aws_iam_role.deploy
  values = { arn = "arn:aws:iam::111122223333:role/artie-acme-artie-deploy" }
}

override_resource {
  target = aws_iam_role_policy.deploy
}

override_resource {
  target = aws_iam_policy.boundary
  values = { arn = "arn:aws:iam::111122223333:policy/artie-acme-boundary" }
}

override_resource {
  target = aws_iam_role.service["cluster"]
  values = { arn = "arn:aws:iam::111122223333:role/artie-acme-cluster" }
}

override_resource {
  target = aws_iam_role.service["node"]
  values = { arn = "arn:aws:iam::111122223333:role/artie-acme-node" }
}

override_resource {
  target = aws_iam_role.service["karpenter-node"]
  values = { arn = "arn:aws:iam::111122223333:role/artie-acme-karpenter-node" }
}

override_resource {
  target = aws_iam_role_policy_attachment.service
}

override_resource {
  target = aws_iam_instance_profile.karpenter_node
}

override_resource {
  target = aws_iam_role.pod["ebs-csi-driver"]
  values = { arn = "arn:aws:iam::111122223333:role/artie-acme-ebs-csi-driver" }
}

override_resource {
  target = aws_iam_role.pod["efs-csi-driver"]
  values = { arn = "arn:aws:iam::111122223333:role/artie-acme-efs-csi-driver" }
}

override_resource {
  target = aws_iam_role.pod["karpenter-controller"]
  values = { arn = "arn:aws:iam::111122223333:role/artie-acme-karpenter-controller" }
}

override_resource {
  target = aws_iam_role.pod["kafka-tiered-storage"]
  values = { arn = "arn:aws:iam::111122223333:role/artie-acme-kafka-tiered-storage" }
}

override_resource {
  target = aws_iam_role_policy_attachment.pod
}

override_resource {
  target = aws_iam_role_policy.karpenter_controller
}

override_resource {
  target = aws_iam_role_policy.efs_cluster_tag
}

override_resource {
  target = aws_iam_role_policy.kafka_tiered_storage
}

override_resource {
  target = aws_iam_role_policy.ebs_kms
}

override_resource {
  target = aws_iam_service_linked_role.nodegroup
}

override_resource {
  target = aws_iam_role_policy.privatelink
}

override_resource {
  target = aws_s3_bucket.redshift_staging
}

override_resource {
  target = aws_s3_bucket_public_access_block.redshift_staging
}

override_resource {
  target = aws_s3_bucket_lifecycle_configuration.redshift_staging
}

override_resource {
  target = aws_iam_role.redshift_staging
  values = { arn = "arn:aws:iam::111122223333:role/artie-acme-redshift-staging" }
}

override_resource {
  target = aws_iam_role_policy.redshift_staging
}

override_resource {
  target = aws_s3_bucket.state
  values = { arn = "arn:aws:s3:::artie-tf-state-artie-acme" }
}

override_resource {
  target = aws_s3_bucket_versioning.state
}

override_resource {
  target = aws_s3_bucket_public_access_block.state
}

run "deploy_role_by_default" {
  command = apply

  assert {
    condition     = length([for a in flatten([for s in jsondecode(aws_iam_role_policy.deploy.policy).Statement : s.Action]) : a if startswith(a, "iam:") && !contains(["iam:GetRole", "iam:ListAttachedRolePolicies", "iam:PassRole"], a)]) == 0
    error_message = "The deploy role can change IAM."
  }

  assert {
    condition     = length([for a in flatten([for s in jsondecode(aws_iam_role_policy.deploy.policy).Statement : s.Action]) : a if can(regex("^(ec2|elasticfilesystem|autoscaling|elasticloadbalancing):", a)) && !can(regex(":Describe", a))]) == 0
    error_message = "The deploy role can write to EC2, EFS, load balancers or Auto Scaling."
  }

  assert {
    condition     = length([for a in flatten([for s in jsondecode(aws_iam_role_policy.deploy.policy).Statement : s.Action]) : a if endswith(a, ":*") || a == "*"]) == 0
    error_message = "The deploy role has all actions of a service."
  }

  assert {
    condition     = length([for a in flatten([for s in jsondecode(aws_iam_role_policy.deploy.policy).Statement : s.Action]) : a if can(regex("(BucketPolicy|Acl)$", a)) && !startswith(a, "s3:Get")]) == 0
    error_message = "The deploy role can change a bucket policy or ACL."
  }

  assert {
    condition     = toset(flatten([for s in jsondecode(aws_iam_role_policy.deploy.policy).Statement : s.Resource if contains(flatten([s.Action]), "iam:PassRole")])) == toset([for r in ["node", "ebs-csi-driver", "efs-csi-driver"] : "arn:aws:iam::111122223333:role/artie-acme-${r}"])
    error_message = "The deploy role must pass only the node role and the two disk driver roles."
  }

  assert {
    condition     = alltrue([for s in jsondecode(aws_iam_role_policy.deploy.policy).Statement : s.Condition.StringEquals["iam:PassedToService"] == "eks.amazonaws.com" if contains(flatten([s.Action]), "iam:PassRole")])
    error_message = "The deploy role must pass roles only to EKS."
  }

  assert {
    condition     = alltrue([for r in flatten([for s in jsondecode(aws_iam_role_policy.deploy.policy).Statement : s.Resource if contains(flatten([s.Action]), "eks:CreateNodegroup")]) : can(regex("(cluster/artie-acme|nodegroup/artie-acme/\\*/\\*)$", r))])
    error_message = "The deploy role must create nodegroups only on this cluster."
  }

  assert {
    condition     = toset(flatten([for s in jsondecode(aws_iam_role_policy.deploy.policy).Statement : s.Resource if anytrue([for a in flatten([s.Action]) : startswith(a, "s3:")])])) == toset(["arn:aws:s3:::artie-tf-state-artie-acme", "arn:aws:s3:::artie-tf-state-artie-acme/*", "arn:aws:s3:::artie-kts-artie-acme-us-east-1"])
    error_message = "The deploy role must reach only the state bucket and the Kafka bucket."
  }

  assert {
    condition     = length(aws_iam_role_policy.privatelink) == 0
    error_message = "PrivateLink permissions must be off by default."
  }

  assert {
    condition     = length(aws_iam_role.redshift_staging) == 0 && length(aws_s3_bucket.redshift_staging) == 0
    error_message = "Redshift staging must be off by default."
  }
}

run "only_artie_with_the_external_id_gets_the_deploy_role" {
  command = apply

  assert {
    condition     = length(jsondecode(aws_iam_role.deploy.assume_role_policy).Statement) == 1
    error_message = "The deploy role must have one trust statement."
  }

  assert {
    condition     = jsondecode(aws_iam_role.deploy.assume_role_policy).Statement[0].Principal == { AWS = "arn:aws:iam::444455556666:user/artie" }
    error_message = "The deploy role must trust only the Artie identity."
  }

  assert {
    condition     = jsondecode(aws_iam_role.deploy.assume_role_policy).Statement[0].Condition.StringEquals["sts:ExternalId"] == "0123456789abcdef"
    error_message = "The deploy role must need the external ID."
  }

  assert {
    condition     = aws_eks_cluster.cluster.vpc_config[0].public_access_cidrs == toset(["192.0.2.1/32"])
    error_message = "Only the Artie addresses may reach the public cluster endpoint."
  }
}

run "boundary_limits_nodes_and_pods" {
  command = apply

  assert {
    condition     = alltrue([for r in [aws_iam_role.service["node"], aws_iam_role.service["karpenter-node"]] : r.permissions_boundary == aws_iam_policy.boundary.arn])
    error_message = "A node role has no boundary."
  }

  assert {
    condition     = alltrue([for r in aws_iam_role.pod : r.permissions_boundary == aws_iam_policy.boundary.arn])
    error_message = "A pod role has no boundary."
  }

  assert {
    condition     = length([for a in flatten([for s in jsondecode(aws_iam_policy.boundary.policy).Statement : s.Action if s.Effect == "Allow"]) : a if startswith(a, "iam:") && !contains(["iam:GetInstanceProfile", "iam:ListInstanceProfiles", "iam:PassRole"], a)]) == 0
    error_message = "The boundary allows an IAM change."
  }

  assert {
    condition     = flatten([for s in jsondecode(aws_iam_policy.boundary.policy).Statement : s.Resource if s.Effect == "Allow" && contains(flatten([s.Action]), "iam:PassRole")]) == ["arn:aws:iam::111122223333:role/artie-acme-karpenter-node"]
    error_message = "Pods must pass only the Karpenter node role."
  }

  assert {
    condition     = length([for s in jsondecode(aws_iam_policy.boundary.policy).Statement : s if s.Effect == "Deny" && contains(flatten([s.Action]), "ec2:CreateNetworkInterface") && try(toset(s.Condition.StringNotEquals["ec2:SubnetID"]) == toset(["subnet-a", "subnet-b"]), false)]) == 1
    error_message = "The boundary must refuse network interfaces outside the given subnets."
  }

  assert {
    condition     = length([for s in jsondecode(aws_iam_policy.boundary.policy).Statement : s if s.Effect == "Deny" && contains(flatten([s.Action]), "ec2:TerminateInstances") && try(s.Condition.StringNotEquals["aws:ResourceTag/kubernetes.io/cluster/artie-acme"] == "owned", false)]) == 1
    error_message = "The boundary must refuse to stop servers of other workloads."
  }

  assert {
    condition     = length([for s in jsondecode(aws_iam_policy.boundary.policy).Statement : s if s.Effect == "Deny" && contains(flatten([s.Action]), "ec2:*") && try(s.Condition.StringNotEquals["aws:RequestedRegion"] == "us-east-1", false)]) == 1
    error_message = "The boundary must refuse other regions."
  }
}

run "karpenter_launches_only_in_the_given_subnets" {
  command = apply

  assert {
    condition     = toset([for r in flatten([for s in jsondecode(aws_iam_role_policy.karpenter_controller.policy).Statement : s.Resource if contains(flatten([s.Action]), "ec2:RunInstances")]) : r if can(regex(":(subnet|security-group)/", r))]) == toset([for r in ["subnet/subnet-a", "subnet/subnet-b", "security-group/sg-cluster"] : "arn:aws:ec2:us-east-1:111122223333:${r}"])
    error_message = "Karpenter must use only the given subnets and the cluster security group."
  }
}

run "each_pod_role_trusts_one_service_account" {
  command = apply

  assert {
    condition     = jsondecode(aws_iam_role.pod["ebs-csi-driver"].assume_role_policy).Statement[0].Condition.StringEquals["oidc.example/id/X:sub"] == "system:serviceaccount:kube-system:ebs-csi-controller-sa"
    error_message = "The ebs-csi-driver role must trust only its own service account."
  }

  assert {
    condition     = jsondecode(aws_iam_role.pod["efs-csi-driver"].assume_role_policy).Statement[0].Condition.StringEquals["oidc.example/id/X:sub"] == "system:serviceaccount:kube-system:efs-csi-controller-sa"
    error_message = "The efs-csi-driver role must trust only its own service account."
  }

  assert {
    condition     = jsondecode(aws_iam_role.pod["karpenter-controller"].assume_role_policy).Statement[0].Condition.StringEquals["oidc.example/id/X:sub"] == "system:serviceaccount:karpenter:karpenter"
    error_message = "The karpenter-controller role must trust only its own service account."
  }

  assert {
    condition     = jsondecode(aws_iam_role.pod["kafka-tiered-storage"].assume_role_policy).Statement[0].Condition.StringEquals["oidc.example/id/X:sub"] == "system:serviceaccount:kafka:artie-kafka-kafka"
    error_message = "The kafka-tiered-storage role must trust only its own service account."
  }
}

run "names_that_artie_expects" {
  command = apply

  assert {
    condition     = aws_iam_role.pod["kafka-tiered-storage"].name == "artie-acme-us-east-1-kts"
    error_message = "Artie finds the Kafka role by this name."
  }

  assert {
    condition     = output.send_to_artie.deploy_identity == aws_iam_role.deploy.arn && output.send_to_artie.region == "us-east-1" && output.send_to_artie.account == "111122223333"
    error_message = "send_to_artie must give the deploy role, region and account."
  }
}

run "customer_can_keep_nodegroup_creation" {
  command = apply

  variables {
    artie_can_create_nodegroups = false
  }

  assert {
    condition     = !anytrue([for a in flatten([for s in jsondecode(aws_iam_role_policy.deploy.policy).Statement : s.Action]) : contains(["eks:CreateNodegroup", "eks:DeleteNodegroup"], a)])
    error_message = "The deploy role can still create or delete nodegroups."
  }

  assert {
    condition     = !contains(flatten([for s in jsondecode(aws_iam_role_policy.deploy.policy).Statement : s.Resource if contains(flatten([s.Action]), "iam:PassRole")]), "arn:aws:iam::111122223333:role/artie-acme-node")
    error_message = "The deploy role can still pass the node role."
  }
}

run "privatelink_adds_only_endpoints_in_this_network" {
  command = apply

  variables {
    enable_privatelink = true
  }

  assert {
    condition     = toset([for a in flatten([for s in jsondecode(aws_iam_role_policy.privatelink[0].policy).Statement : s.Action]) : a if !startswith(a, "ec2:Describe")]) == toset(["ec2:CreateTags", "ec2:CreateVpcEndpoint", "ec2:DeleteVpcEndpoints", "vpce:AllowMultiRegion"])
    error_message = "PrivateLink must add only endpoint actions."
  }

  assert {
    condition     = toset([for r in flatten([for s in jsondecode(aws_iam_role_policy.privatelink[0].policy).Statement : s.Resource if contains(flatten([s.Action]), "ec2:CreateVpcEndpoint")]) : r if !endswith(r, "vpc-endpoint/*")]) == toset([for r in ["subnet/subnet-a", "subnet/subnet-b", "vpc/vpc-1", "security-group/sg-cluster"] : "arn:aws:ec2:us-east-1:111122223333:${r}"])
    error_message = "Endpoints must stay in the network of this cluster."
  }

  assert {
    condition     = alltrue([for s in jsondecode(aws_iam_role_policy.privatelink[0].policy).Statement : s.Condition.StringEquals["aws:ResourceTag/ManagedBy"] == "artie-dashboard" if contains(flatten([s.Action]), "ec2:DeleteVpcEndpoints")])
    error_message = "Artie must delete only endpoints that it made."
  }

  assert {
    condition     = alltrue([for s in jsondecode(aws_iam_role_policy.privatelink[0].policy).Statement : s.Condition.StringEquals["ec2:CreateAction"] == "CreateVpcEndpoint" if contains(flatten([s.Action]), "ec2:CreateTags")])
    error_message = "Artie must tag an endpoint only when it creates it."
  }

  assert {
    condition     = length([for s in jsondecode(aws_iam_role_policy.privatelink[0].policy).Statement : s if contains(flatten([s.Action]), "ec2:DeleteVpcEndpoints")]) > 0 && alltrue([for s in jsondecode(aws_iam_role_policy.privatelink[0].policy).Statement : s.Condition.StringEqualsIfExists["aws:ResourceTag/ArtieVpcId"] == "vpc-1" if contains(flatten([s.Action]), "ec2:DeleteVpcEndpoints")])
    error_message = "Artie must not delete endpoints tagged for another VPC. Endpoints from 1.0.0 have no tag and must stay deletable."
  }

  assert {
    condition     = length([for s in jsondecode(aws_iam_role_policy.privatelink[0].policy).Statement : s if contains(flatten([s.Action]), "ec2:CreateVpcEndpoint") && contains(flatten([s.Resource]), "arn:aws:ec2:us-east-1:111122223333:vpc-endpoint/*")]) > 0 && alltrue([for s in jsondecode(aws_iam_role_policy.privatelink[0].policy).Statement : s.Condition.StringEquals["aws:RequestTag/ArtieVpcId"] == "vpc-1" if contains(flatten([s.Action]), "ec2:CreateVpcEndpoint") && contains(flatten([s.Resource]), "arn:aws:ec2:us-east-1:111122223333:vpc-endpoint/*")])
    error_message = "Each new endpoint must carry the VPC tag that the delete statement checks."
  }
}

run "image_prefix_allows_only_repositories_under_it" {
  command = apply

  variables {
    image_repositories = ["artie/*", "mirror/reader"]
  }

  assert {
    condition     = toset(flatten([for s in jsondecode(aws_iam_policy.boundary.policy).Statement : s.NotResource if s.Sid == "NoImagesFromThisAccount"])) == toset(["arn:aws:ecr:us-east-1:111122223333:repository/artie/*", "arn:aws:ecr:us-east-1:111122223333:repository/mirror/reader"])
    error_message = "The nodes must pull only from the named repositories and the repositories under a prefix."
  }
}

run "redshift_role_reaches_only_its_bucket" {
  command = apply

  variables {
    enable_redshift_staging = true
    redshift_staging_id     = "fedcba9876543210"
  }

  assert {
    condition     = toset(flatten([for s in jsondecode(aws_iam_role_policy.redshift_staging[0].policy).Statement : s.Action])) == toset(["s3:GetObject", "s3:ListBucket", "s3:PutObject"])
    error_message = "The Redshift role must only read, write and list files."
  }

  assert {
    condition     = toset(flatten([for s in jsondecode(aws_iam_role_policy.redshift_staging[0].policy).Statement : s.Resource])) == toset(["arn:aws:s3:::artie-rs-artie-acme-us-east-1", "arn:aws:s3:::artie-rs-artie-acme-us-east-1/*"])
    error_message = "The Redshift role must reach only its own bucket."
  }

  assert {
    condition     = jsondecode(aws_iam_role.redshift_staging[0].assume_role_policy).Statement[0].Condition.StringEquals["sts:ExternalId"] == "fedcba9876543210"
    error_message = "The Redshift role must need its own ID."
  }
}

run "disk_key_grants_are_only_for_aws_services" {
  command = apply

  variables {
    ebs_kms_key_arn = "arn:aws:kms:us-east-1:111122223333:key/disks"
  }

  assert {
    condition     = alltrue([for s in jsondecode(aws_iam_role_policy.ebs_kms["ebs-csi-driver"].policy).Statement : s.Condition.Bool["kms:GrantIsForAWSResource"] == "true" if contains(flatten([s.Action]), "kms:CreateGrant")])
    error_message = "Pods must not give other accounts access to the disk key."
  }

  assert {
    condition     = toset(flatten([for s in jsondecode(aws_iam_role_policy.ebs_kms["ebs-csi-driver"].policy).Statement : s.Resource])) == toset(["arn:aws:kms:us-east-1:111122223333:key/disks"])
    error_message = "Pods must use only the given key."
  }
}

run "destroy_keeps_a_full_state_bucket_by_default" {
  command = apply

  assert {
    condition     = aws_s3_bucket.state.force_destroy == false
    error_message = "A destroy must not delete Artie's state unless the customer asks for it."
  }
}

run "customer_can_let_destroy_empty_the_buckets" {
  command = apply

  variables {
    enable_redshift_staging    = true
    force_destroy_state_bucket = true
    redshift_staging_id        = "fedcba9876543210"
  }

  assert {
    condition     = aws_s3_bucket.state.force_destroy && aws_s3_bucket.redshift_staging[0].force_destroy
    error_message = "A destroy must delete the files in the state and Redshift staging buckets."
  }
}

run "refuses_a_key_that_is_turned_off" {
  command = plan

  variables {
    ebs_kms_key_arn = "arn:aws:kms:us-east-1:111122223333:key/disks"
    use_ebs_kms_key = false
  }

  expect_failures = [aws_iam_policy.boundary]
}

run "boundary_fits_the_aws_size_limit_with_two_image_repositories" {
  command = apply

  variables {
    claim_check_buckets     = ["artie-cc-00000000-0000-0000-0000-000000000000-us-east-1"]
    ebs_kms_key_arn         = "arn:aws:kms:us-east-1:111122223333:key/00000000-0000-0000-0000-000000000000"
    enable_privatelink      = true
    enable_node_ssm         = true
    enable_redshift_staging = true
    image_repositories      = ["artie/reader", "artie/transfer"]
    redshift_staging_id     = "fedcba9876543210"
  }

  assert {
    condition     = length(jsonencode(jsondecode(aws_iam_policy.boundary.policy))) <= 6144
    error_message = "AWS refuses a managed policy over 6,144 characters."
  }
}

run "refuses_a_bad_cluster_name" {
  command = plan

  variables {
    cluster_name = "Acme-"
  }

  expect_failures = [var.cluster_name]
}

run "refuses_a_short_external_id" {
  command = plan

  variables {
    external_id = "short"
  }

  expect_failures = [var.external_id]
}

run "refuses_a_bucket_that_is_not_claim_check" {
  command = plan

  variables {
    claim_check_buckets = ["customer-data"]
  }

  expect_failures = [var.claim_check_buckets]
}

run "refuses_a_wildcard_image_repository" {
  command = plan

  variables {
    image_repositories = ["*"]
  }

  expect_failures = [var.image_repositories]
}

run "refuses_a_wildcard_inside_an_image_repository_name" {
  command = plan

  variables {
    image_repositories = ["artie/rea*"]
  }

  expect_failures = [var.image_repositories]
}

run "refuses_the_deploy_id_for_redshift" {
  command = plan

  variables {
    enable_redshift_staging = true
    redshift_staging_id     = "0123456789abcdef"
  }

  expect_failures = [aws_iam_role.redshift_staging]
}

run "refuses_two_subnets_in_one_zone" {
  command = plan

  override_data {
    target = data.aws_subnet.private[1]
    values = { availability_zone = "us-east-1a" }
  }

  expect_failures = [aws_efs_mount_target.artie]
}

run "adopt_inputs_change_nothing_by_default" {
  command = apply

  assert {
    condition     = contains(keys(aws_iam_role.service), "cluster") && aws_eks_cluster.cluster.role_arn == aws_iam_role.service["cluster"].arn
    error_message = "A new cluster must get its own cluster role."
  }

  assert {
    condition     = aws_eks_cluster.cluster.access_config[0].authentication_mode == "API"
    error_message = "A new cluster must use access entries only."
  }

  assert {
    condition     = length(aws_ec2_tag.cluster_subnets) == 4 && length(aws_ec2_tag.load_balancer_subnets) == 2 && length(aws_ec2_tag.internal_load_balancer_subnets) == 2
    error_message = "The subnets must be tagged by default."
  }

  assert {
    condition     = !anytrue([for k in keys(aws_iam_role_policy_attachment.service) : endswith(k, "/AmazonSSMManagedInstanceCore")])
    error_message = "Systems Manager must be off by default."
  }

  assert {
    condition     = !anytrue([for s in jsondecode(aws_iam_policy.boundary.policy).Statement : try(s.Sid, "") == "SystemsManagerAgent"])
    error_message = "The boundary must not allow Systems Manager by default."
  }
}

run "adopt_an_existing_cluster" {
  command = apply

  variables {
    cluster_role_arn    = "arn:aws:iam::111122223333:role/artie-eks-cluster-role"
    kafka_bucket_name   = "artie-acme-kafka-old"
    kafka_role_name     = "artie-acme-kafka-tiered-storage"
    authentication_mode = "API_AND_CONFIG_MAP"
    tag_subnets         = false
    enable_node_ssm     = true
  }

  assert {
    condition     = aws_eks_cluster.cluster.access_config[0].authentication_mode == "API_AND_CONFIG_MAP"
    error_message = "An existing cluster must be able to keep the aws-auth ConfigMap."
  }

  assert {
    condition     = !contains(keys(aws_iam_role.service), "cluster") && !anytrue([for k in keys(aws_iam_role_policy_attachment.service) : startswith(k, "cluster/")])
    error_message = "The module must not create or change a cluster role when cluster_role_arn is set."
  }

  assert {
    condition     = aws_eks_cluster.cluster.role_arn == "arn:aws:iam::111122223333:role/artie-eks-cluster-role"
    error_message = "The cluster must keep its existing role."
  }

  assert {
    condition     = contains(flatten([for s in jsondecode(aws_iam_role_policy.deploy.policy).Statement : s.Resource if try(s.Sid, "") == "ReadRoles"]), "arn:aws:iam::111122223333:role/artie-eks-cluster-role")
    error_message = "The deploy role must be able to read the existing cluster role."
  }

  assert {
    condition     = toset(flatten([for s in jsondecode(aws_iam_role_policy.deploy.policy).Statement : s.Resource if contains(flatten([s.Action]), "iam:PassRole")])) == toset([for r in ["node", "ebs-csi-driver", "efs-csi-driver"] : "arn:aws:iam::111122223333:role/artie-acme-${r}"])
    error_message = "The deploy role must not pass the existing cluster role."
  }

  assert {
    condition     = aws_iam_role.pod["kafka-tiered-storage"].name == "artie-acme-kafka-tiered-storage" && aws_iam_role.pod["kafka-tiered-storage"].permissions_boundary == aws_iam_policy.boundary.arn
    error_message = "The Kafka role must keep its existing name and get the boundary."
  }

  assert {
    condition     = contains(flatten([for s in jsondecode(aws_iam_role_policy.deploy.policy).Statement : s.Resource]), "arn:aws:s3:::artie-acme-kafka-old") && !strcontains(aws_iam_role_policy.deploy.policy, "artie-kts-artie-acme-us-east-1")
    error_message = "The deploy role must use the existing Kafka bucket only."
  }

  assert {
    condition     = strcontains(aws_iam_policy.boundary.policy, "arn:aws:s3:::artie-acme-kafka-old") && !strcontains(aws_iam_policy.boundary.policy, "artie-kts-artie-acme-us-east-1")
    error_message = "The boundary must use the existing Kafka bucket only."
  }

  assert {
    condition     = length(aws_ec2_tag.cluster_subnets) + length(aws_ec2_tag.load_balancer_subnets) + length(aws_ec2_tag.internal_load_balancer_subnets) == 0
    error_message = "tag_subnets = false must not tag any subnet."
  }

  assert {
    condition     = alltrue([for r in ["node", "karpenter-node"] : contains(keys(aws_iam_role_policy_attachment.service), "${r}/AmazonSSMManagedInstanceCore")])
    error_message = "enable_node_ssm must attach the Systems Manager policy to both node roles."
  }

  assert {
    condition     = length([for s in jsondecode(aws_iam_policy.boundary.policy).Statement : s if try(s.Sid, "") == "SystemsManagerAgent" && s.Effect == "Allow"]) == 1
    error_message = "enable_node_ssm must let the Systems Manager agent through the boundary."
  }

  assert {
    condition     = toset(flatten([for s in jsondecode(aws_iam_policy.boundary.policy).Statement : s.Action if try(s.Sid, "") == "SystemsManagerAgent"])) == toset(["ec2messages:AcknowledgeMessage", "ec2messages:DeleteMessage", "ec2messages:FailMessage", "ec2messages:GetEndpoint", "ec2messages:GetMessages", "ec2messages:SendReply", "ssm:DescribeAssociation", "ssm:DescribeDocument", "ssm:GetDeployablePatchSnapshotForInstance", "ssm:GetDocument", "ssm:GetManifest", "ssm:ListAssociations", "ssm:ListInstanceAssociations", "ssm:PutComplianceItems", "ssm:PutConfigurePackageResult", "ssm:PutInventory", "ssm:UpdateAssociationStatus", "ssm:UpdateInstanceAssociationStatus", "ssm:UpdateInstanceInformation", "ssmmessages:CreateControlChannel", "ssmmessages:CreateDataChannel", "ssmmessages:OpenControlChannel", "ssmmessages:OpenDataChannel"])
    error_message = "The Systems Manager statement must have only the agent actions. Nodes must not read the account's Parameter Store."
  }

  assert {
    condition     = length(jsonencode(jsondecode(aws_iam_policy.boundary.policy))) <= 6144
    error_message = "AWS refuses a managed policy over 6,144 characters."
  }
}

run "refuses_a_cluster_role_that_is_not_an_arn" {
  command = plan

  variables {
    cluster_role_arn = "artie-eks-cluster-role"
  }

  expect_failures = [var.cluster_role_arn]
}

run "refuses_a_kafka_bucket_outside_artie" {
  command = plan

  variables {
    kafka_bucket_name = "acme-data"
  }

  expect_failures = [var.kafka_bucket_name]
}

run "refuses_a_cluster_without_access_entries" {
  command = plan

  variables {
    authentication_mode = "CONFIG_MAP"
  }

  expect_failures = [var.authentication_mode]
}
