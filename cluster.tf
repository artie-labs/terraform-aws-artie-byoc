# The customer applies this module in their own account. It creates everything Artie needs but must not control:
# the IAM roles, their permissions boundary, the cluster, the file system and the Terraform state bucket.

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  account_id  = data.aws_caller_identity.current.account_id
  region      = data.aws_region.current.region
  ec2         = "arn:aws:ec2:${local.region}:${local.account_id}"
  eks         = "arn:aws:eks:${local.region}:${local.account_id}"
  cluster_arn = "${local.eks}:cluster/${var.cluster_name}"
  cluster_tag = "kubernetes.io/cluster/${var.cluster_name}"
  oidc_url    = trimprefix(aws_eks_cluster.cluster.identity[0].oidc[0].issuer, "https://")
  subnet_arns = [for id in var.subnet_ids : "${local.ec2}:subnet/${id}"]

  # Artie expects exactly this name, unless the bucket already exists.
  kafka_bucket  = coalesce(var.kafka_bucket_name, "artie-kts-${var.cluster_name}-${local.region}")
  artie_buckets = concat([local.kafka_bucket], var.claim_check_buckets)
  bucket_arns   = [for b in local.artie_buckets : "arn:aws:s3:::${b}"]

  # The EFS driver tags each access point it creates with this key and the cluster name (add-on setting clusterTagKey).
  efs_cluster_tag = "eks:eks-cluster-name"
}

resource "aws_eks_cluster" "cluster" {
  name                      = var.cluster_name
  role_arn                  = local.cluster_role_arn
  version                   = var.kubernetes_version
  enabled_cluster_log_types = ["api", "audit", "authenticator", "controllerManager", "scheduler"]

  access_config {
    authentication_mode                         = var.authentication_mode
    bootstrap_cluster_creator_admin_permissions = true
  }

  vpc_config {
    endpoint_private_access = true
    endpoint_public_access  = true
    public_access_cidrs     = var.artie_cidrs
    subnet_ids              = var.subnet_ids
  }

  # Artie upgrades Kubernetes in place.
  lifecycle {
    ignore_changes = [version]
  }

  # The state bucket outlives the cluster on a destroy. Artie's access does not, so Artie must tear down first.
  depends_on = [aws_iam_role_policy_attachment.service, aws_s3_bucket.state]
}

# Lets pods in this cluster use their IAM roles.
resource "aws_iam_openid_connect_provider" "cluster" {
  url            = aws_eks_cluster.cluster.identity[0].oidc[0].issuer
  client_id_list = ["sts.amazonaws.com"]
}

# The load balancer controller in the cluster finds its subnets by this tag.
resource "aws_ec2_tag" "cluster_subnets" {
  count = var.tag_subnets ? length(var.subnet_ids) + length(var.load_balancer_subnet_ids) : 0

  resource_id = concat(var.subnet_ids, var.load_balancer_subnet_ids)[count.index]
  key         = local.cluster_tag
  value       = "shared"
}

resource "aws_ec2_tag" "load_balancer_subnets" {
  count = var.tag_subnets ? length(var.load_balancer_subnet_ids) : 0

  resource_id = var.load_balancer_subnet_ids[count.index]
  key         = "kubernetes.io/role/elb"
  value       = "1"
}

# Without this, AWS can put an internal load balancer in a public subnet.
resource "aws_ec2_tag" "internal_load_balancer_subnets" {
  count = var.tag_subnets ? length(var.subnet_ids) : 0

  resource_id = var.subnet_ids[count.index]
  key         = "kubernetes.io/role/internal-elb"
  value       = "1"
}

# Artie's Karpenter setup finds the cluster security group by this tag.
resource "aws_ec2_tag" "karpenter_discovery" {
  resource_id = aws_eks_cluster.cluster.vpc_config[0].cluster_security_group_id
  key         = "karpenter.sh/discovery"
  value       = var.cluster_name
}

resource "aws_eks_access_entry" "artie" {
  cluster_name  = aws_eks_cluster.cluster.name
  principal_arn = aws_iam_role.deploy.arn
}

resource "aws_eks_access_policy_association" "artie" {
  cluster_name  = aws_eks_cluster.cluster.name
  principal_arn = aws_eks_access_entry.artie.principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

  access_scope {
    type = "cluster"
  }
}

resource "aws_eks_access_entry" "karpenter_node" {
  cluster_name  = aws_eks_cluster.cluster.name
  principal_arn = aws_iam_role.service["karpenter-node"].arn
  type          = "EC2_LINUX"
}

# In a new account, reading the AWS-managed key creates it. Without this, the first file system can fail because the
# key does not exist yet.
data "aws_kms_key" "efs" {
  key_id = "alias/aws/elasticfilesystem"
}

resource "aws_efs_file_system" "artie" {
  encrypted       = true
  kms_key_id      = data.aws_kms_key.efs.arn
  throughput_mode = "elastic"
  tags            = { Name = var.cluster_name }
}

data "aws_subnet" "private" {
  # Not for_each: the subnet IDs are unknown when the same run creates the subnets.
  count = length(var.subnet_ids)
  id    = var.subnet_ids[count.index]
}

resource "aws_efs_mount_target" "artie" {
  count = length(var.subnet_ids)

  file_system_id  = aws_efs_file_system.artie.id
  subnet_id       = var.subnet_ids[count.index]
  security_groups = [aws_eks_cluster.cluster.vpc_config[0].cluster_security_group_id]

  lifecycle {
    # EFS allows one mount target per availability zone.
    precondition {
      condition     = length(distinct([for s in data.aws_subnet.private : s.availability_zone])) == length(var.subnet_ids)
      error_message = "subnet_ids must have exactly one subnet in each availability zone."
    }
  }
}
