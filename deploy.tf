# The role Artie assumes. It has no IAM, EC2, security group, file system or Auto Scaling writes, except PrivateLink
# endpoints when enable_privatelink is true (privatelink.tf).

locals {
  # EKS installs these two drivers as add-ons, so Artie passes their roles to EKS.
  driver_role_arns = [for name in ["ebs-csi-driver", "efs-csi-driver"] : aws_iam_role.pod[name].arn]
}

data "aws_iam_policy_document" "deploy_trust" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "AWS"
      identifiers = [var.artie_principal_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "sts:ExternalId"
      values   = [var.external_id]
    }
  }
}

resource "aws_iam_role" "deploy" {
  name               = "${var.cluster_name}-artie-deploy"
  assume_role_policy = data.aws_iam_policy_document.deploy_trust.json
}

resource "aws_iam_role_policy" "deploy" {
  name   = "artie-deploy"
  role   = aws_iam_role.deploy.id
  policy = data.aws_iam_policy_document.deploy.json
}

data "aws_iam_policy_document" "deploy" {
  statement {
    sid = "ReadsWithNoResourceScope"
    actions = [
      "ec2:DescribeInstances",
      "ec2:DescribeSecurityGroups",
      "ec2:DescribeSubnets",
      "ec2:DescribeVolumesModifications",
      "ec2:DescribeVpcs",
      "eks:DescribeAddonConfiguration",
      "eks:DescribeAddonVersions",
      "eks:DescribeClusterVersions",
      "eks:ListClusters",
      "elasticloadbalancing:Describe*",
      "logs:DescribeLogGroups",
    ]
    resources = ["*"]
  }

  # AWS checks eks:TagResource on the cluster when an add-on or nodegroup is created with tags.
  statement {
    sid = "Cluster"
    actions = [
      "eks:CreateAddon",
      "eks:DescribeCluster",
      "eks:DescribeInsight",
      "eks:DescribeUpdate",
      "eks:List*",
      "eks:TagResource",
      "eks:UpdateClusterVersion",
    ]
    resources = [local.cluster_arn]
  }

  statement {
    sid = "InsideTheCluster"
    actions = [
      "eks:DeleteAddon",
      "eks:DescribeAddon",
      "eks:DescribeNodegroup",
      "eks:DescribeUpdate",
      "eks:ListTagsForResource",
      "eks:ListUpdates",
      "eks:TagResource",
      "eks:UntagResource",
      "eks:UpdateAddon",
      "eks:UpdateNodegroupConfig",
      "eks:UpdateNodegroupVersion",
    ]
    resources = [
      "${local.eks}:addon/${var.cluster_name}/*/*",
      "${local.eks}:nodegroup/${var.cluster_name}/*/*",
    ]
  }

  dynamic "statement" {
    for_each = var.artie_can_create_nodegroups ? [1] : []

    content {
      sid       = "Nodegroups"
      actions   = ["eks:CreateNodegroup", "eks:DeleteNodegroup"]
      resources = [local.cluster_arn, "${local.eks}:nodegroup/${var.cluster_name}/*/*"]
    }
  }

  dynamic "statement" {
    for_each = var.artie_can_create_nodegroups ? [1] : []

    content {
      sid       = "PassNodeRoleToEks"
      actions   = ["iam:PassRole"]
      resources = [aws_iam_role.service["node"].arn]

      condition {
        test     = "StringEquals"
        variable = "iam:PassedToService"
        values   = ["eks.amazonaws.com"]
      }
    }
  }

  # CreateNodegroup reads the cluster role, the node role and the nodegroup service-linked role as the caller.
  statement {
    sid     = "ReadRoles"
    actions = ["iam:GetRole", "iam:ListAttachedRolePolicies"]
    resources = concat(local.driver_role_arns, [
      aws_iam_role.service["cluster"].arn,
      aws_iam_role.service["node"].arn,
      "arn:aws:iam::${local.account_id}:role/aws-service-role/eks-nodegroup.amazonaws.com/AWSServiceRoleForAmazonEKSNodegroup",
    ])
  }

  statement {
    sid       = "PassDriverRolesToEks"
    actions   = ["iam:PassRole"]
    resources = local.driver_role_arns

    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["eks.amazonaws.com"]
    }
  }

  statement {
    sid       = "StateBucket"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.state.arn]
  }

  statement {
    sid       = "StateObjects"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${aws_s3_bucket.state.arn}/*"]
  }

  # Only the named buckets, and never their bucket policy or ACLs.
  statement {
    sid = "ArtieBuckets"
    actions = [
      "s3:CreateBucket",
      "s3:DeleteBucket",
      "s3:Get*Configuration",
      "s3:GetBucket*",
      "s3:ListBucket*",
      "s3:ListTagsForResource",
      "s3:PutBucketPublicAccessBlock",
      "s3:PutBucketTagging",
      "s3:PutBucketVersioning",
      "s3:PutEncryptionConfiguration",
      "s3:PutLifecycleConfiguration",
      "s3:TagResource",
      "s3:UntagResource",
    ]
    resources = local.bucket_arns
  }

  statement {
    sid     = "ClusterLogs"
    actions = ["logs:DescribeLogStreams", "logs:FilterLogEvents", "logs:GetLogEvents"]
    resources = [
      "arn:aws:logs:${local.region}:${local.account_id}:log-group:/aws/eks/${var.cluster_name}/cluster",
      "arn:aws:logs:${local.region}:${local.account_id}:log-group:/aws/eks/${var.cluster_name}/cluster:*",
    ]
  }
}
