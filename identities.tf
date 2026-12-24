# Roles that AWS services and pods use. Artie can pass them to EKS but cannot change them.

locals {
  node_policies = concat(
    ["AmazonEKSWorkerNodePolicy", "AmazonEC2ContainerRegistryReadOnly", "AmazonEKS_CNI_Policy"],
    var.enable_node_ssm ? ["AmazonSSMManagedInstanceCore"] : [],
  )

  service_roles = merge(var.cluster_role_arn != null ? {} : {
    cluster = {
      service  = "eks.amazonaws.com"
      policies = ["AmazonEKSClusterPolicy"]
    }
    }, {
    node = {
      service  = "ec2.amazonaws.com"
      policies = local.node_policies
    }
    karpenter-node = {
      service  = "ec2.amazonaws.com"
      policies = local.node_policies
    }
  })

  cluster_role_arn = var.cluster_role_arn != null ? var.cluster_role_arn : aws_iam_role.service["cluster"].arn

  # Each role trusts only its own service account, through the cluster's OIDC provider.
  pod_roles = {
    ebs-csi-driver = {
      service_account = "kube-system:ebs-csi-controller-sa"
      policy          = "service-role/AmazonEBSCSIDriverPolicy"
    }
    efs-csi-driver = {
      service_account = "kube-system:efs-csi-controller-sa"
      policy          = "service-role/AmazonEFSCSIDriverPolicy"
    }
    karpenter-controller = {
      service_account = "karpenter:karpenter"
      policy          = null
    }
    kafka-tiered-storage = {
      service_account = "kafka:artie-kafka-kafka"
      policy          = null
    }
  }

  attachments = merge([
    for role, cfg in local.service_roles : { for p in cfg.policies : "${role}/${p}" => { role = role, policy = p } }
  ]...)
}

data "aws_iam_policy_document" "service_trust" {
  for_each = local.service_roles

  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = [each.value.service]
    }
  }
}

resource "aws_iam_role" "service" {
  for_each = local.service_roles

  name               = "${var.cluster_name}-${each.key}"
  assume_role_policy = data.aws_iam_policy_document.service_trust[each.key].json
  # The cluster role makes load balancers and their security groups, which the boundary does not cover.
  permissions_boundary = each.key == "cluster" ? null : aws_iam_policy.boundary.arn
}

resource "aws_iam_role_policy_attachment" "service" {
  for_each = local.attachments

  role       = aws_iam_role.service[each.value.role].name
  policy_arn = "arn:aws:iam::aws:policy/${each.value.policy}"
}

resource "aws_iam_instance_profile" "karpenter_node" {
  name = "${var.cluster_name}-karpenter-node"
  role = aws_iam_role.service["karpenter-node"].name
}

data "aws_iam_policy_document" "pod_trust" {
  for_each = local.pod_roles

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.cluster.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_url}:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_url}:sub"
      values   = ["system:serviceaccount:${each.value.service_account}"]
    }
  }
}

resource "aws_iam_role" "pod" {
  for_each = local.pod_roles

  # Artie expects this name for the Kafka role, unless the role already exists.
  name                 = each.key == "kafka-tiered-storage" ? coalesce(var.kafka_role_name, "${var.cluster_name}-${local.region}-kts") : "${var.cluster_name}-${each.key}"
  assume_role_policy   = data.aws_iam_policy_document.pod_trust[each.key].json
  permissions_boundary = aws_iam_policy.boundary.arn
}

resource "aws_iam_role_policy_attachment" "pod" {
  for_each = { for role, cfg in local.pod_roles : role => cfg.policy if cfg.policy != null }

  role       = aws_iam_role.pod[each.key].name
  policy_arn = "arn:aws:iam::aws:policy/${each.value}"
}

resource "aws_iam_role_policy" "karpenter_controller" {
  name   = "karpenter-controller"
  role   = aws_iam_role.pod["karpenter-controller"].id
  policy = data.aws_iam_policy_document.karpenter_controller.json
}

resource "aws_iam_role_policy" "efs_cluster_tag" {
  name   = "efs-cluster-tag"
  role   = aws_iam_role.pod["efs-csi-driver"].id
  policy = data.aws_iam_policy_document.efs_cluster_tag.json
}

# AmazonEFSCSIDriverPolicy allows only its own tag on new access points. The driver also adds the cluster tag
# (add-on settings clusterName and clusterTagKey), so allow that tag too, and only when it creates an access point.
data "aws_iam_policy_document" "efs_cluster_tag" {
  statement {
    sid       = "CreateWithClusterTag"
    actions   = ["elasticfilesystem:CreateAccessPoint"]
    resources = [aws_efs_file_system.artie.arn]

    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/${local.efs_cluster_tag}"
      values   = [var.cluster_name]
    }

    condition {
      test     = "ForAllValues:StringEquals"
      variable = "aws:TagKeys"
      values   = ["efs.csi.aws.com/cluster", local.efs_cluster_tag]
    }
  }

  statement {
    sid     = "TagOnlyAtCreation"
    actions = ["elasticfilesystem:TagResource"]
    # The access point does not exist yet when AWS checks this, so it cannot be named. Like the AWS managed policy,
    # use * and let the conditions limit it.
    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "elasticfilesystem:CreateAction"
      values   = ["CreateAccessPoint"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/${local.efs_cluster_tag}"
      values   = [var.cluster_name]
    }

    condition {
      test     = "ForAllValues:StringEquals"
      variable = "aws:TagKeys"
      values   = ["efs.csi.aws.com/cluster", local.efs_cluster_tag]
    }
  }
}

resource "aws_iam_role_policy" "kafka_tiered_storage" {
  name   = "kafka-tiered-storage"
  role   = aws_iam_role.pod["kafka-tiered-storage"].id
  policy = data.aws_iam_policy_document.kafka_tiered_storage.json
}

locals {
  # Known at plan time when the caller sets use_ebs_kms_key, so the count below also works when the key's ARN is not
  # known: the key is new, or an earlier destroy already deleted it.
  use_ebs_kms_key = var.use_ebs_kms_key != null ? var.use_ebs_kms_key : var.ebs_kms_key_arn != null
}

resource "aws_iam_role_policy" "ebs_kms" {
  for_each = local.use_ebs_kms_key ? toset(["karpenter-controller", "ebs-csi-driver"]) : toset([])

  name   = "ebs-kms"
  role   = aws_iam_role.pod[each.value].id
  policy = data.aws_iam_policy_document.ebs_kms[0].json
}

data "aws_iam_policy_document" "ebs_kms" {
  count = local.use_ebs_kms_key ? 1 : 0

  statement {
    sid       = "DisksOnOneKey"
    actions   = ["kms:Encrypt", "kms:Decrypt", "kms:ReEncrypt*", "kms:GenerateDataKey*", "kms:DescribeKey"]
    resources = [var.ebs_kms_key_arn]

    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["ec2.${local.region}.amazonaws.com"]
    }
  }

  statement {
    sid       = "GrantsOnlyForDisks"
    actions   = ["kms:CreateGrant"]
    resources = [var.ebs_kms_key_arn]

    condition {
      test     = "Bool"
      variable = "kms:GrantIsForAWSResource"
      values   = ["true"]
    }

    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["ec2.${local.region}.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "kafka_tiered_storage" {
  statement {
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:AbortMultipartUpload"]
    resources = ["arn:aws:s3:::${local.kafka_bucket}/${var.cluster_name}/*"]

    condition {
      test     = "StringEquals"
      variable = "aws:ResourceAccount"
      values   = [local.account_id]
    }
  }

  statement {
    actions   = ["s3:ListBucket"]
    resources = ["arn:aws:s3:::${local.kafka_bucket}"]

    condition {
      test     = "StringEquals"
      variable = "aws:ResourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_iam_service_linked_role" "nodegroup" {
  count = var.create_nodegroup_service_linked_role ? 1 : 0

  aws_service_name = "eks-nodegroup.amazonaws.com"
}
