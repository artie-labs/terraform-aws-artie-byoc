# Off by default. Lets Artie create PrivateLink endpoints to your databases, only in this cluster's network.

locals {
  vpc_id = aws_eks_cluster.cluster.vpc_config[0].vpc_id
}

data "aws_iam_policy_document" "privatelink" {
  statement {
    sid       = "ReadEndpoints"
    actions   = ["ec2:DescribeVpcEndpoints"]
    resources = ["*"]
  }

  # AWS checks each of these separately, and only the endpoint itself has the request tags and the service name.
  statement {
    sid     = "CreateEndpointsOnlyInThisNetwork"
    actions = ["ec2:CreateVpcEndpoint"]
    resources = concat(local.subnet_arns, [
      "${local.ec2}:vpc/${local.vpc_id}",
      "${local.ec2}:security-group/${aws_eks_cluster.cluster.vpc_config[0].cluster_security_group_id}",
    ])
  }

  # com.amazonaws.vpce.* is a service that a company publishes, not an AWS service such as S3.
  statement {
    sid       = "CreateOnlyTaggedEndpoints"
    actions   = ["ec2:CreateVpcEndpoint"]
    resources = ["${local.ec2}:vpc-endpoint/*"]

    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/ManagedBy"
      values   = ["artie-dashboard"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/ArtieVpcId"
      values   = [local.vpc_id]
    }

    condition {
      test     = "StringLike"
      variable = "ec2:VpceServiceName"
      values   = ["com.amazonaws.vpce.*"]
    }
  }

  statement {
    sid       = "TagEndpointsOnlyAtCreation"
    actions   = ["ec2:CreateTags"]
    resources = ["${local.ec2}:vpc-endpoint/*"]

    condition {
      test     = "StringEquals"
      variable = "ec2:CreateAction"
      values   = ["CreateVpcEndpoint"]
    }
  }

  statement {
    sid       = "DeleteOnlyArtieEndpoints"
    actions   = ["ec2:DeleteVpcEndpoints"]
    resources = ["${local.ec2}:vpc-endpoint/*"]

    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/ManagedBy"
      values   = ["artie-dashboard"]
    }

    # AWS has no VPC condition for deletes. This tag keeps an Artie cluster in another VPC from deleting these endpoints.
    # Endpoints made with 1.0.0 have no such tag and cannot get it later, so they stay deletable.
    condition {
      test     = "StringEqualsIfExists"
      variable = "aws:ResourceTag/ArtieVpcId"
      values   = [local.vpc_id]
    }
  }

  # Needed when the database is in another region. It gives no access without the statements above.
  statement {
    sid       = "ReachServicesInOtherRegions"
    actions   = ["vpce:AllowMultiRegion"]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "privatelink" {
  count = var.enable_privatelink ? 1 : 0

  name   = "privatelink"
  role   = aws_iam_role.deploy.id
  policy = data.aws_iam_policy_document.privatelink.json
}
