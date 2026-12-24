# The most that the node and pod roles can ever do. It also narrows the AWS-managed policies on them, which allow
# some volume, instance and network interface changes on any resource in the account.

resource "aws_iam_policy" "boundary" {
  name   = "${var.cluster_name}-boundary"
  policy = data.aws_iam_policy_document.boundary.json

  lifecycle {
    precondition {
      condition     = var.use_ebs_kms_key != false || var.ebs_kms_key_arn == null
      error_message = "ebs_kms_key_arn is set, but use_ebs_kms_key is false, so the key would not be used."
    }
  }
}

data "aws_iam_policy_document" "boundary" {
  statement {
    sid = "ActionsInUse"
    actions = [
      "ec2:AssignIpv6Addresses",
      "ec2:AssignPrivateIpAddresses",
      "ec2:AttachNetworkInterface",
      "ec2:AttachVolume",
      "ec2:CreateFleet",
      "ec2:CreateLaunchTemplate",
      "ec2:CreateNetworkInterface",
      "ec2:CreateTags",
      "ec2:CreateVolume",
      "ec2:DeleteLaunchTemplate",
      "ec2:DeleteNetworkInterface",
      "ec2:DeleteVolume",
      "ec2:Describe*",
      "ec2:DetachNetworkInterface",
      "ec2:DetachVolume",
      "ec2:ModifyNetworkInterfaceAttribute",
      "ec2:ModifyVolume",
      "ec2:RebootInstances",
      "ec2:RunInstances",
      "ec2:TerminateInstances",
      "ec2:UnassignPrivateIpAddresses",
      "ecr:BatchCheckLayerAvailability",
      "ecr:BatchGetImage",
      "ecr:Get*",
      "eks:DescribeCluster",
      "elasticfilesystem:DeleteAccessPoint",
      "elasticfilesystem:Describe*",
      "elasticfilesystem:TagResource",
      "iam:GetInstanceProfile",
      "iam:ListInstanceProfiles",
      "pricing:GetProducts",
    ]
    resources = ["*"]
  }

  statement {
    sid       = "AccessPointsOnlyOnThisFileSystem"
    actions   = ["elasticfilesystem:CreateAccessPoint"]
    resources = [aws_efs_file_system.artie.arn]
  }

  statement {
    sid       = "ReadPublicAmiIds"
    actions   = ["ssm:GetParameter"]
    resources = ["arn:aws:ssm:${local.region}::parameter/aws/service/*"]
  }

  dynamic "statement" {
    for_each = var.enable_node_ssm ? [1] : []

    content {
      sid = "SystemsManagerAgent"
      # AmazonSSMManagedInstanceCore without ssm:GetParameter*, which would let nodes read every parameter in the account.
      # The agent gets Run Command jobs and sends results through ec2messages, and Session Manager sessions through
      # ssmmessages. These are all the actions of both, listed instead of "*". They have no resource-level permissions.
      actions = [
        "ec2messages:AcknowledgeMessage",
        "ec2messages:DeleteMessage",
        "ec2messages:FailMessage",
        "ec2messages:GetEndpoint",
        "ec2messages:GetMessages",
        "ec2messages:SendReply",
        "ssm:DescribeAssociation",
        "ssm:DescribeDocument",
        "ssm:GetDeployablePatchSnapshotForInstance",
        "ssm:GetDocument",
        "ssm:GetManifest",
        "ssm:ListAssociations",
        "ssm:ListInstanceAssociations",
        "ssm:PutComplianceItems",
        "ssm:PutConfigurePackageResult",
        "ssm:PutInventory",
        "ssm:UpdateAssociationStatus",
        "ssm:UpdateInstanceAssociationStatus",
        "ssm:UpdateInstanceInformation",
        "ssmmessages:CreateControlChannel",
        "ssmmessages:CreateDataChannel",
        "ssmmessages:OpenControlChannel",
        "ssmmessages:OpenDataChannel",
      ]
      resources = ["*"]
    }
  }

  statement {
    sid       = "ArtieBuckets"
    actions   = ["s3:AbortMultipartUpload", "s3:DeleteObject", "s3:GetObject", "s3:ListBucket", "s3:PutObject"]
    resources = concat(local.bucket_arns, [for a in local.bucket_arns : "${a}/*"])
  }

  statement {
    sid       = "PassOnlyTheNodeRole"
    actions   = ["iam:PassRole"]
    resources = ["arn:aws:iam::${local.account_id}:role/${var.cluster_name}-karpenter-node"]
  }

  dynamic "statement" {
    for_each = local.use_ebs_kms_key ? [var.ebs_kms_key_arn] : []

    content {
      sid       = "OneKey"
      actions   = ["kms:CreateGrant", "kms:Decrypt", "kms:DescribeKey", "kms:Encrypt", "kms:GenerateDataKey*", "kms:ReEncrypt*"]
      resources = [statement.value]
    }
  }

  statement {
    sid    = "OnlyThisClustersDisksAndInstances"
    effect = "Deny"
    actions = [
      "ec2:AttachNetworkInterface",
      "ec2:AttachVolume",
      "ec2:DeleteVolume",
      "ec2:DetachNetworkInterface",
      "ec2:DetachVolume",
      "ec2:ModifyVolume",
      "ec2:RebootInstances",
      "ec2:TerminateInstances",
    ]
    resources = ["${local.ec2}:volume/*", "${local.ec2}:instance/*"]

    condition {
      test     = "StringNotEquals"
      variable = "aws:ResourceTag/${local.cluster_tag}"
      values   = ["owned"]
    }
  }

  statement {
    sid    = "OnlyNetworkInterfacesInTheseSubnets"
    effect = "Deny"
    actions = [
      "ec2:AssignIpv6Addresses",
      "ec2:AssignPrivateIpAddresses",
      "ec2:AttachNetworkInterface",
      "ec2:DeleteNetworkInterface",
      "ec2:DetachNetworkInterface",
      "ec2:ModifyNetworkInterfaceAttribute",
      "ec2:RunInstances",
      "ec2:UnassignPrivateIpAddresses",
    ]
    resources = ["${local.ec2}:network-interface/*"]

    condition {
      test     = "ArnNotEquals"
      variable = "ec2:Subnet"
      values   = local.subnet_arns
    }
  }

  # A network interface has no ec2:Subnet until it exists, so creating one is checked on the subnet itself.
  statement {
    sid       = "CreateNetworkInterfacesOnlyInTheseSubnets"
    effect    = "Deny"
    actions   = ["ec2:CreateNetworkInterface"]
    resources = ["${local.ec2}:subnet/*"]

    condition {
      test     = "StringNotEquals"
      variable = "ec2:SubnetID"
      values   = var.subnet_ids
    }
  }

  # The AWS networking policy lets nodes tag any network interface. A new one has no ec2:Subnet yet, so skip those.
  statement {
    sid       = "TagNetworkInterfacesOnlyInTheseSubnets"
    effect    = "Deny"
    actions   = ["ec2:CreateTags"]
    resources = ["${local.ec2}:network-interface/*"]

    condition {
      test     = "ArnNotEquals"
      variable = "ec2:Subnet"
      values   = local.subnet_arns
    }

    condition {
      test     = "Null"
      variable = "ec2:Subnet"
      values   = ["false"]
    }
  }

  # The other EC2 and EFS limits name this region, so refuse every other region outright.
  statement {
    sid       = "OnlyThisRegion"
    effect    = "Deny"
    actions   = ["ec2:*", "elasticfilesystem:*"]
    resources = ["*"]

    condition {
      test     = "StringNotEquals"
      variable = "aws:RequestedRegion"
      values   = [local.region]
    }
  }

  # Artie only needs blank disks, so no disk can copy another workload's snapshot.
  statement {
    sid       = "NoDisksFromSnapshots"
    effect    = "Deny"
    actions   = ["ec2:CreateVolume"]
    resources = ["arn:aws:ec2:*::snapshot/*"]
  }

  # Artie's images come from public registries and AWS's add-on registries, not from this account's repositories, except
  # the ones in image_repositories.
  statement {
    sid           = "NoImagesFromThisAccount"
    effect        = "Deny"
    actions       = ["ecr:BatchCheckLayerAvailability", "ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer"]
    resources     = length(var.image_repositories) == 0 ? ["arn:aws:ecr:*:${local.account_id}:repository/*"] : null
    not_resources = length(var.image_repositories) == 0 ? null : [for r in var.image_repositories : "arn:aws:ecr:${local.region}:${local.account_id}:repository/${r}"]

    # not_resources also matches AWS's add-on registries, so limit the refusal to this account.
    dynamic "condition" {
      for_each = length(var.image_repositories) == 0 ? [] : [1]

      content {
        test     = "StringEquals"
        variable = "aws:ResourceAccount"
        values   = [local.account_id]
      }
    }
  }

  # Access points carry this cluster's name, so the EFS driver can only create, tag and delete its own.
  statement {
    sid       = "OnlyThisClustersAccessPoints"
    effect    = "Deny"
    actions   = ["elasticfilesystem:CreateAccessPoint", "elasticfilesystem:TagResource"]
    resources = ["*"]

    condition {
      test     = "StringNotEquals"
      variable = "aws:RequestTag/${local.efs_cluster_tag}"
      values   = [var.cluster_name]
    }
  }

  statement {
    sid       = "TagAccessPointsOnlyAtCreation"
    effect    = "Deny"
    actions   = ["elasticfilesystem:TagResource"]
    resources = ["*"]

    condition {
      test     = "StringNotEquals"
      variable = "elasticfilesystem:CreateAction"
      values   = ["CreateAccessPoint"]
    }
  }

  statement {
    sid       = "DeleteOnlyThisClustersAccessPoints"
    effect    = "Deny"
    actions   = ["elasticfilesystem:DeleteAccessPoint"]
    resources = ["*"]

    condition {
      test     = "StringNotEquals"
      variable = "aws:ResourceTag/${local.efs_cluster_tag}"
      values   = [var.cluster_name]
    }
  }
}
