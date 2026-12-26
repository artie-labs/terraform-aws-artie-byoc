# Artie BYOC on AWS

This Terraform module creates the resources that [Artie](https://www.artie.com) needs in your AWS account. You apply it. Artie does not get permission to create or change IAM roles.

For a security review, see the [IAM policy reference](#iam-policy-reference) below.

## What it creates

- An EKS cluster and its IAM OIDC provider, which lets pods use their IAM roles
- Eight IAM roles, a permissions boundary and an instance profile. The Redshift option adds one role and one S3 bucket.
- The AWS service-linked role for EKS nodegroups, if your account does not have it
- An encrypted EFS file system
- An S3 bucket for Artie's Terraform state
- Kubernetes tags on the subnets that you give

It does not create a VPC, subnets or a NAT gateway.

## Before you start

1. Use a VPC that is only for Artie. AWS cannot limit a nodegroup to some subnets of a VPC.
2. Set DNS support and DNS hostnames to on in the VPC.
3. Create private subnets with a NAT route in at least two availability zones. Use /22 or larger. One NAT gateway is enough for a test. For production, use one NAT gateway in each availability zone.
4. Create public subnets in the same availability zones. The load balancer uses them.
5. Install Terraform 1.5 or later. Use an identity that can create IAM roles and OIDC providers.
6. See if your account has the nodegroup role:

   ```
   aws iam get-role --role-name AWSServiceRoleForAmazonEKSNodegroup
   ```

   If AWS shows the role, set `create_nodegroup_service_linked_role` to `false`.
7. Recommended: add an S3 gateway endpoint to the route tables of the private subnets. AWS does not charge for it. Without it, Kafka's S3 traffic goes through your NAT gateway, and AWS charges for that traffic.

## Install

1. Copy `examples/complete/main.tf` into an empty folder and edit it:
   - Set the region in the `provider` block. If you use the S3 backend, set the region there too.
   - Set the cluster name and the subnets. You can use outputs of your network Terraform for the subnets. Put the subnets in the same order of availability zones in the two lists.
   - Paste the values that Artie gives you without changes. The table in "Settings" tells what each value is.
2. Download the module and the AWS provider:

   ```
   terraform init
   ```

3. Examine the changes:

   ```
   terraform plan
   ```

4. Create the resources. This takes about 15 minutes.

   ```
   terraform apply
   ```

5. Show the values for Artie:

   ```
   terraform output send_to_artie
   ```

   Send the result to Artie, with the private subnet IDs.

Artie then creates the nodegroup, the add-ons and the Kafka bucket with the limited role. Artie can manage only the buckets that the module names: the Kafka bucket, and each claim check bucket in `claim_check_buckets`. Artie cannot change a bucket policy or ACL.

Keep the Terraform state. You need it for updates and to delete the resources.

## What Artie can do

- The role that Artie uses cannot create or change IAM roles or policies. It cannot write directly to EC2, security groups, EFS or Auto Scaling. The one exception is PrivateLink endpoints, if you set `enable_privatelink` to `true`.
- Artie is cluster admin in this EKS cluster. Artie can start servers through Karpenter. The permissions boundary limits them to your subnets.
- Kubernetes load balancer services use the cluster role. The boundary does not limit that role.

## Connect Artie to your databases

Artie cannot make these changes for you:

- **VPC peering, Transit Gateway and VPN:** create the connection, the routes and the security group rules yourself.
- **PrivateLink:** set `enable_privatelink` to `true`. Artie then creates and deletes the endpoints. It can use only the private subnets in `subnet_ids` and the cluster security group, or AWS refuses the endpoint. Each endpoint has the tag `ArtieVpcId` with the ID of this VPC. Artie can delete only endpoints that have the tag `ManagedBy = artie-dashboard`. If an endpoint has a different VPC in `ArtieVpcId`, Artie cannot delete it. This protection works only when every Artie cluster in the account uses version 1.1.0 or later.
- **VPC Lattice:** this module does not support it. Speak to Artie first.

Artie runs Kafka in the cluster with Strimzi. This module does not support Amazon MSK.

## Destinations that load from S3

- **Redshift:** set `enable_redshift_staging` to `true` and paste `redshift_staging_id` from Artie. The module creates a bucket and a role that can use only that bucket. AWS deletes the files after 7 days.
- **Databricks and Delta Lake:** create the bucket and its access yourself. Artie tells you what it needs.

## Settings

| Setting | Default | Use |
| --- | --- | --- |
| `cluster_name` | Required | Lowercase letters, digits and hyphens. Start with a letter. Do not end with a hyphen. 38 characters or less. Put your company name in it, because S3 bucket names contain it and must be unique across all of AWS. |
| `subnet_ids` | Required | Private subnets for the cluster, the nodes and the file system. Give one subnet for each availability zone. |
| `load_balancer_subnet_ids` | Required | Public subnets for the load balancer |
| `kubernetes_version` | From Artie | The Kubernetes version of the first install |
| `artie_principal_arn` | From Artie | The Artie identity that can use the deploy role |
| `external_id` | From Artie | The external ID for the deploy role. Keep it private. |
| `artie_cidrs` | From Artie | The Artie addresses that can connect to the public endpoint of the cluster API |
| `claim_check_buckets` | `[]` | Claim check bucket names. Artie gives you the names when Artie turns on claim check. |
| `create_nodegroup_service_linked_role` | `true` | Set to `false` if the account already has the role |
| `artie_can_create_nodegroups` | `true` | Set to `false` to create the nodegroup yourself |
| `enable_privatelink` | `false` | Set to `true` to let Artie create PrivateLink endpoints to your databases |
| `enable_redshift_staging` | `false` | Set to `true` if you use Redshift as a destination |
| `redshift_staging_id` | From Artie | The ID that Artie uses to get the Redshift role. It must be different from `external_id`. |
| `image_repositories` | `[]` | Names of ECR repositories in the same account and region that the servers can pull images from. To allow all repositories under a prefix, end the name with `/*`, for example `artie/*`. Use it only if you keep copies of Artie's images. |
| `ebs_kms_key_arn` | None | Your KMS key for disks. Its key policy must let IAM policies in your account give access to the key. |
| `use_ebs_kms_key` | None | Set to `true` if the same Terraform creates the key in `ebs_kms_key_arn`. Do not set it if the key already exists. |
| `force_destroy_state_bucket` | `false` | Set to `true` only to delete the module. See "Delete". |

### Settings for a cluster that already exists

Use these only if Artie built your cluster before this module, and Artie sends you the values. Leave them out for a new cluster.

| Setting | Default | Use |
| --- | --- | --- |
| `cluster_role_arn` | None | The ARN of the role that the cluster uses now. AWS cannot change the role of a cluster, so without it the plan replaces the cluster. The module then does not create or change a cluster role. |
| `kafka_bucket_name` | `artie-kts-<cluster>-<region>` | The name of the Kafka tiered storage bucket, if it has a different name |
| `kafka_role_name` | `<cluster>-<region>-kts` | The name of the Kafka tiered storage role, if it has a different name |
| `authentication_mode` | `API` | Set to `API_AND_CONFIG_MAP` to keep the `aws-auth` ConfigMap working, for example if your team signs in through it. With `API`, only EKS access entries work, and AWS cannot change it back. |
| `tag_subnets` | `true` | Set to `false` if you manage the subnet tags yourself. On a cluster that already exists, new tags can move load balancers to other subnets. |
| `enable_node_ssm` | `false` | Set to `true` to let the AWS Systems Manager agent run on the nodes, for example for your own security scanner. The nodes still cannot read Parameter Store. |

## Updates

Each release has a version number, and `CHANGELOG.md` tells what changed. To update, change `version` in your `module` block. Then run `terraform init -upgrade`, examine `terraform plan`, and run `terraform apply`. Nothing changes in your account until you apply.

Use an exact version, not a range. Then you see each permission change before it applies.

If you installed from a zip file, change `source` from `./module` to `artie-labs/artie-byoc/aws`, add `version`, and keep the module name `artie`. Copy the `output` block from `examples/complete/main.tf` too, because old zip files use outputs that no longer exist. If you change nothing else and your zip file has the same module version, the plan shows no resource changes.

If Artie changes its IP addresses, Artie sends you a new `artie_cidrs` list. Paste it and apply again. Artie cannot change this list itself, and it loses access to the cluster until you apply.

Do not change the Kubernetes version here. Artie upgrades the cluster, and this module ignores the version after the first install.

## Delete

**Run `terraform destroy` only after Artie confirms that its teardown is done.** An early destroy removes Artie's access to the cluster, even if the destroy fails. Then Artie cannot delete its resources. If you ran it too early and it failed, run `terraform apply` to give Artie its access again.

Do the steps in this order. If a step stops before its end, do it again. This is safe.

1. Tell Artie. Artie stops the pipelines. Then Artie deletes its PrivateLink endpoints, Kafka, the load balancers and the Karpenter servers.
2. When Artie tells you that Kafka is gone, empty the Kafka bucket and each claim check bucket. Artie cannot delete objects in them. Keep the empty buckets.

   ```
   aws s3 rm --recursive s3://artie-kts-CLUSTER_NAME-REGION
   ```

3. Set `force_destroy_state_bucket` to `true`. If the same Terraform creates your KMS key, also set `use_ebs_kms_key` to `true`. Then run `terraform apply`. The settings have no effect on a destroy until you apply them.
4. Tell Artie. Artie deletes the nodegroup, the add-ons and the empty buckets.
5. When Artie confirms that its teardown is done, run `terraform destroy`. This also deletes the files in the state bucket and in the Redshift staging bucket.
6. Delete your network last, because this module tags your subnets. If the same Terraform creates your network, step 5 deletes it in the correct order.
7. Delete the CloudWatch log group `/aws/eks/CLUSTER_NAME/cluster`. EKS creates it, so Terraform does not delete it.

If you use version 1.1.0 or earlier, update the module before step 3.

## Tests

The tests in `tests/` check the permissions in this module. They use no AWS account and create nothing. You need Terraform 1.7 or later.

```
terraform init
terraform test
```

The tests show what each policy says. They do not show how AWS applies it.

## IAM policy reference

These examples use a fictitious cluster (`artie-acme`) in `us-east-1`. Account IDs, external IDs, network IDs and resource names are examples. Check your own Terraform plan for the values that apply to you.

Start with the default policies. Each optional section shows how one setting changes those policies. If `create_nodegroup_service_linked_role = false`, Terraform skips creation of the EKS service-linked role.

<!-- BEGIN GENERATED IAM -->

<details>
<summary>Role assignments, AWS-managed policies and EKS access</summary>

The deploy role has cluster administrator access. The permissions boundary limits the node and pod roles. AWS maintains the policies listed by ARN.

#### Role and cluster configuration

```json
{
  "AWS-managed policies": {
    "artie-acme-cluster": [
      "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
    ],
    "artie-acme-ebs-csi-driver": [
      "arn:aws:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy"
    ],
    "artie-acme-efs-csi-driver": [
      "arn:aws:iam::aws:policy/service-role/AmazonEFSCSIDriverPolicy"
    ],
    "artie-acme-karpenter-node": [
      "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly",
      "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy",
      "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
    ],
    "artie-acme-node": [
      "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly",
      "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy",
      "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
    ]
  },
  "Permissions boundaries": {
    "artie-acme-ebs-csi-driver": "arn:aws:iam::111122223333:policy/artie-acme-boundary",
    "artie-acme-efs-csi-driver": "arn:aws:iam::111122223333:policy/artie-acme-boundary",
    "artie-acme-karpenter-controller": "arn:aws:iam::111122223333:policy/artie-acme-boundary",
    "artie-acme-karpenter-node": "arn:aws:iam::111122223333:policy/artie-acme-boundary",
    "artie-acme-node": "arn:aws:iam::111122223333:policy/artie-acme-boundary",
    "artie-acme-us-east-1-kts": "arn:aws:iam::111122223333:policy/artie-acme-boundary"
  },
  "aws_eks_access_entry.artie": {
    "cluster_name": "artie-acme",
    "kubernetes_groups": [],
    "principal_arn": "arn:aws:iam::111122223333:role/artie-acme-artie-deploy"
  },
  "aws_eks_access_entry.karpenter_node": {
    "cluster_name": "artie-acme",
    "kubernetes_groups": [],
    "principal_arn": "arn:aws:iam::111122223333:role/artie-acme-karpenter-node",
    "type": "EC2_LINUX"
  },
  "aws_eks_access_policy_association.artie": {
    "access_scope": [
      {
        "namespaces": null,
        "type": "cluster"
      }
    ],
    "policy_arn": "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy",
    "principal_arn": "arn:aws:iam::111122223333:role/artie-acme-artie-deploy"
  },
  "aws_iam_instance_profile.karpenter_node": {
    "name": "artie-acme-karpenter-node",
    "role": "artie-acme-karpenter-node"
  },
  "aws_iam_openid_connect_provider.cluster": {
    "client_id_list": [
      "sts.amazonaws.com"
    ],
    "url": "https://oidc.example/id/X"
  },
  "aws_iam_service_linked_role.nodegroup[0]": {
    "aws_service_name": "eks-nodegroup.amazonaws.com"
  }
}
```

</details>

<details>
<summary>Trust policies</summary>

#### artie-acme-artie-deploy · trust policy

```json
{
  "Statement": [
    {
      "Action": "sts:AssumeRole",
      "Condition": {
        "StringEquals": {
          "sts:ExternalId": "0123456789abcdef"
        }
      },
      "Effect": "Allow",
      "Principal": {
        "AWS": "arn:aws:iam::444455556666:user/artie"
      }
    }
  ],
  "Version": "2012-10-17"
}
```

#### artie-acme-ebs-csi-driver · trust policy

```json
{
  "Statement": [
    {
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": {
          "oidc.example/id/X:aud": "sts.amazonaws.com",
          "oidc.example/id/X:sub": "system:serviceaccount:kube-system:ebs-csi-controller-sa"
        }
      },
      "Effect": "Allow",
      "Principal": {
        "Federated": "arn:aws:iam::111122223333:oidc-provider/oidc.example/id/X"
      }
    }
  ],
  "Version": "2012-10-17"
}
```

#### artie-acme-efs-csi-driver · trust policy

```json
{
  "Statement": [
    {
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": {
          "oidc.example/id/X:aud": "sts.amazonaws.com",
          "oidc.example/id/X:sub": "system:serviceaccount:kube-system:efs-csi-controller-sa"
        }
      },
      "Effect": "Allow",
      "Principal": {
        "Federated": "arn:aws:iam::111122223333:oidc-provider/oidc.example/id/X"
      }
    }
  ],
  "Version": "2012-10-17"
}
```

#### artie-acme-us-east-1-kts · trust policy

```json
{
  "Statement": [
    {
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": {
          "oidc.example/id/X:aud": "sts.amazonaws.com",
          "oidc.example/id/X:sub": "system:serviceaccount:kafka:artie-kafka-kafka"
        }
      },
      "Effect": "Allow",
      "Principal": {
        "Federated": "arn:aws:iam::111122223333:oidc-provider/oidc.example/id/X"
      }
    }
  ],
  "Version": "2012-10-17"
}
```

#### artie-acme-karpenter-controller · trust policy

```json
{
  "Statement": [
    {
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": {
          "oidc.example/id/X:aud": "sts.amazonaws.com",
          "oidc.example/id/X:sub": "system:serviceaccount:karpenter:karpenter"
        }
      },
      "Effect": "Allow",
      "Principal": {
        "Federated": "arn:aws:iam::111122223333:oidc-provider/oidc.example/id/X"
      }
    }
  ],
  "Version": "2012-10-17"
}
```

#### artie-acme-cluster · trust policy

```json
{
  "Statement": [
    {
      "Action": "sts:AssumeRole",
      "Effect": "Allow",
      "Principal": {
        "Service": "eks.amazonaws.com"
      }
    }
  ],
  "Version": "2012-10-17"
}
```

#### artie-acme-karpenter-node · trust policy

```json
{
  "Statement": [
    {
      "Action": "sts:AssumeRole",
      "Effect": "Allow",
      "Principal": {
        "Service": "ec2.amazonaws.com"
      }
    }
  ],
  "Version": "2012-10-17"
}
```

#### artie-acme-node · trust policy

```json
{
  "Statement": [
    {
      "Action": "sts:AssumeRole",
      "Effect": "Allow",
      "Principal": {
        "Service": "ec2.amazonaws.com"
      }
    }
  ],
  "Version": "2012-10-17"
}
```

</details>

<details>
<summary>Inline policies</summary>

#### artie-acme-artie-deploy · artie-deploy

```json
{
  "Statement": [
    {
      "Action": [
        "logs:DescribeLogGroups",
        "elasticloadbalancing:Describe*",
        "eks:ListClusters",
        "eks:DescribeClusterVersions",
        "eks:DescribeAddonVersions",
        "eks:DescribeAddonConfiguration",
        "ec2:DescribeVpcs",
        "ec2:DescribeVolumesModifications",
        "ec2:DescribeSubnets",
        "ec2:DescribeSecurityGroups",
        "ec2:DescribeInstances"
      ],
      "Effect": "Allow",
      "Resource": "*",
      "Sid": "ReadsWithNoResourceScope"
    },
    {
      "Action": [
        "eks:UpdateClusterVersion",
        "eks:TagResource",
        "eks:List*",
        "eks:DescribeUpdate",
        "eks:DescribeInsight",
        "eks:DescribeCluster",
        "eks:CreateAddon"
      ],
      "Effect": "Allow",
      "Resource": "arn:aws:eks:us-east-1:111122223333:cluster/artie-acme",
      "Sid": "Cluster"
    },
    {
      "Action": [
        "eks:UpdateNodegroupVersion",
        "eks:UpdateNodegroupConfig",
        "eks:UpdateAddon",
        "eks:UntagResource",
        "eks:TagResource",
        "eks:ListUpdates",
        "eks:ListTagsForResource",
        "eks:DescribeUpdate",
        "eks:DescribeNodegroup",
        "eks:DescribeAddon",
        "eks:DeleteAddon"
      ],
      "Effect": "Allow",
      "Resource": [
        "arn:aws:eks:us-east-1:111122223333:nodegroup/artie-acme/*/*",
        "arn:aws:eks:us-east-1:111122223333:addon/artie-acme/*/*"
      ],
      "Sid": "InsideTheCluster"
    },
    {
      "Action": [
        "eks:DeleteNodegroup",
        "eks:CreateNodegroup"
      ],
      "Effect": "Allow",
      "Resource": [
        "arn:aws:eks:us-east-1:111122223333:nodegroup/artie-acme/*/*",
        "arn:aws:eks:us-east-1:111122223333:cluster/artie-acme"
      ],
      "Sid": "Nodegroups"
    },
    {
      "Action": "iam:PassRole",
      "Condition": {
        "StringEquals": {
          "iam:PassedToService": "eks.amazonaws.com"
        }
      },
      "Effect": "Allow",
      "Resource": "arn:aws:iam::111122223333:role/artie-acme-node",
      "Sid": "PassNodeRoleToEks"
    },
    {
      "Action": [
        "iam:ListAttachedRolePolicies",
        "iam:GetRole"
      ],
      "Effect": "Allow",
      "Resource": [
        "arn:aws:iam::111122223333:role/aws-service-role/eks-nodegroup.amazonaws.com/AWSServiceRoleForAmazonEKSNodegroup",
        "arn:aws:iam::111122223333:role/artie-acme-node",
        "arn:aws:iam::111122223333:role/artie-acme-efs-csi-driver",
        "arn:aws:iam::111122223333:role/artie-acme-ebs-csi-driver",
        "arn:aws:iam::111122223333:role/artie-acme-cluster"
      ],
      "Sid": "ReadRoles"
    },
    {
      "Action": "iam:PassRole",
      "Condition": {
        "StringEquals": {
          "iam:PassedToService": "eks.amazonaws.com"
        }
      },
      "Effect": "Allow",
      "Resource": [
        "arn:aws:iam::111122223333:role/artie-acme-efs-csi-driver",
        "arn:aws:iam::111122223333:role/artie-acme-ebs-csi-driver"
      ],
      "Sid": "PassDriverRolesToEks"
    },
    {
      "Action": "s3:ListBucket",
      "Effect": "Allow",
      "Resource": "arn:aws:s3:::artie-tf-state-artie-acme",
      "Sid": "StateBucket"
    },
    {
      "Action": [
        "s3:PutObject",
        "s3:GetObject",
        "s3:DeleteObject"
      ],
      "Effect": "Allow",
      "Resource": "arn:aws:s3:::artie-tf-state-artie-acme/*",
      "Sid": "StateObjects"
    },
    {
      "Action": [
        "s3:UntagResource",
        "s3:TagResource",
        "s3:PutLifecycleConfiguration",
        "s3:PutEncryptionConfiguration",
        "s3:PutBucketVersioning",
        "s3:PutBucketTagging",
        "s3:PutBucketPublicAccessBlock",
        "s3:ListTagsForResource",
        "s3:ListBucket*",
        "s3:GetBucket*",
        "s3:Get*Configuration",
        "s3:DeleteBucket",
        "s3:CreateBucket"
      ],
      "Effect": "Allow",
      "Resource": "arn:aws:s3:::artie-kts-artie-acme-us-east-1",
      "Sid": "ArtieBuckets"
    },
    {
      "Action": [
        "logs:GetLogEvents",
        "logs:FilterLogEvents",
        "logs:DescribeLogStreams"
      ],
      "Effect": "Allow",
      "Resource": [
        "arn:aws:logs:us-east-1:111122223333:log-group:/aws/eks/artie-acme/cluster:*",
        "arn:aws:logs:us-east-1:111122223333:log-group:/aws/eks/artie-acme/cluster"
      ],
      "Sid": "ClusterLogs"
    }
  ],
  "Version": "2012-10-17"
}
```

#### artie-acme-efs-csi-driver · efs-cluster-tag

```json
{
  "Statement": [
    {
      "Action": "elasticfilesystem:CreateAccessPoint",
      "Condition": {
        "ForAllValues:StringEquals": {
          "aws:TagKeys": [
            "efs.csi.aws.com/cluster",
            "eks:eks-cluster-name"
          ]
        },
        "StringEquals": {
          "aws:RequestTag/eks:eks-cluster-name": "artie-acme"
        }
      },
      "Effect": "Allow",
      "Resource": "arn:aws:elasticfilesystem:us-east-1:111122223333:file-system/fs-1",
      "Sid": "CreateWithClusterTag"
    },
    {
      "Action": "elasticfilesystem:TagResource",
      "Condition": {
        "ForAllValues:StringEquals": {
          "aws:TagKeys": [
            "efs.csi.aws.com/cluster",
            "eks:eks-cluster-name"
          ]
        },
        "StringEquals": {
          "aws:RequestTag/eks:eks-cluster-name": "artie-acme",
          "elasticfilesystem:CreateAction": "CreateAccessPoint"
        }
      },
      "Effect": "Allow",
      "Resource": "*",
      "Sid": "TagOnlyAtCreation"
    }
  ],
  "Version": "2012-10-17"
}
```

#### artie-acme-us-east-1-kts · kafka-tiered-storage

```json
{
  "Statement": [
    {
      "Action": [
        "s3:PutObject",
        "s3:GetObject",
        "s3:DeleteObject",
        "s3:AbortMultipartUpload"
      ],
      "Condition": {
        "StringEquals": {
          "aws:ResourceAccount": "111122223333"
        }
      },
      "Effect": "Allow",
      "Resource": "arn:aws:s3:::artie-kts-artie-acme-us-east-1/artie-acme/*"
    },
    {
      "Action": "s3:ListBucket",
      "Condition": {
        "StringEquals": {
          "aws:ResourceAccount": "111122223333"
        }
      },
      "Effect": "Allow",
      "Resource": "arn:aws:s3:::artie-kts-artie-acme-us-east-1"
    }
  ],
  "Version": "2012-10-17"
}
```

#### artie-acme-karpenter-controller · karpenter-controller

```json
{
  "Statement": [
    {
      "Action": [
        "ec2:RunInstances",
        "ec2:CreateFleet"
      ],
      "Effect": "Allow",
      "Resource": [
        "arn:aws:ec2:us-east-1::snapshot/*",
        "arn:aws:ec2:us-east-1::image/*",
        "arn:aws:ec2:us-east-1:111122223333:subnet/subnet-b",
        "arn:aws:ec2:us-east-1:111122223333:subnet/subnet-a",
        "arn:aws:ec2:us-east-1:111122223333:security-group/sg-cluster"
      ],
      "Sid": "LaunchInputs"
    },
    {
      "Action": [
        "ec2:RunInstances",
        "ec2:CreateFleet"
      ],
      "Condition": {
        "StringEquals": {
          "aws:ResourceTag/kubernetes.io/cluster/artie-acme": "owned"
        },
        "StringLike": {
          "aws:ResourceTag/karpenter.sh/nodepool": "*"
        }
      },
      "Effect": "Allow",
      "Resource": "arn:aws:ec2:us-east-1:111122223333:launch-template/*",
      "Sid": "LaunchFromOwnTemplates"
    },
    {
      "Action": [
        "ec2:RunInstances",
        "ec2:CreateLaunchTemplate",
        "ec2:CreateFleet"
      ],
      "Condition": {
        "StringEquals": {
          "aws:RequestTag/kubernetes.io/cluster/artie-acme": "owned"
        },
        "StringLike": {
          "aws:RequestTag/karpenter.sh/nodepool": "*"
        }
      },
      "Effect": "Allow",
      "Resource": [
        "arn:aws:ec2:us-east-1:111122223333:volume/*",
        "arn:aws:ec2:us-east-1:111122223333:spot-instances-request/*",
        "arn:aws:ec2:us-east-1:111122223333:network-interface/*",
        "arn:aws:ec2:us-east-1:111122223333:launch-template/*",
        "arn:aws:ec2:us-east-1:111122223333:instance/*",
        "arn:aws:ec2:us-east-1:111122223333:fleet/*"
      ],
      "Sid": "CreateTagged"
    },
    {
      "Action": "ec2:CreateTags",
      "Condition": {
        "StringEquals": {
          "aws:RequestTag/kubernetes.io/cluster/artie-acme": "owned",
          "ec2:CreateAction": [
            "RunInstances",
            "CreateFleet",
            "CreateLaunchTemplate"
          ]
        }
      },
      "Effect": "Allow",
      "Resource": [
        "arn:aws:ec2:us-east-1:111122223333:volume/*",
        "arn:aws:ec2:us-east-1:111122223333:spot-instances-request/*",
        "arn:aws:ec2:us-east-1:111122223333:network-interface/*",
        "arn:aws:ec2:us-east-1:111122223333:launch-template/*",
        "arn:aws:ec2:us-east-1:111122223333:instance/*",
        "arn:aws:ec2:us-east-1:111122223333:fleet/*"
      ],
      "Sid": "TagOnlyAtCreation"
    },
    {
      "Action": "ec2:CreateTags",
      "Condition": {
        "ForAllValues:StringEquals": {
          "aws:TagKeys": [
            "eks:eks-cluster-name",
            "karpenter.sh/nodeclaim",
            "Name"
          ]
        },
        "StringEquals": {
          "aws:ResourceTag/kubernetes.io/cluster/artie-acme": "owned"
        },
        "StringLike": {
          "aws:ResourceTag/karpenter.sh/nodepool": "*"
        }
      },
      "Effect": "Allow",
      "Resource": "arn:aws:ec2:us-east-1:111122223333:instance/*",
      "Sid": "NameOwnNodes"
    },
    {
      "Action": [
        "ec2:TerminateInstances",
        "ec2:RebootInstances",
        "ec2:DeleteLaunchTemplate"
      ],
      "Condition": {
        "StringEquals": {
          "aws:ResourceTag/kubernetes.io/cluster/artie-acme": "owned"
        },
        "StringLike": {
          "aws:ResourceTag/karpenter.sh/nodepool": "*"
        }
      },
      "Effect": "Allow",
      "Resource": [
        "arn:aws:ec2:us-east-1:111122223333:launch-template/*",
        "arn:aws:ec2:us-east-1:111122223333:instance/*"
      ],
      "Sid": "DeleteOrRebootOwn"
    },
    {
      "Action": [
        "pricing:GetProducts",
        "iam:ListInstanceProfiles",
        "ec2:DescribeSubnets",
        "ec2:DescribeSpotPriceHistory",
        "ec2:DescribeSecurityGroups",
        "ec2:DescribePlacementGroups",
        "ec2:DescribeLaunchTemplates",
        "ec2:DescribeInstances",
        "ec2:DescribeInstanceTypes",
        "ec2:DescribeInstanceTypeOfferings",
        "ec2:DescribeInstanceStatus",
        "ec2:DescribeImages",
        "ec2:DescribeCapacityReservations",
        "ec2:DescribeAvailabilityZones"
      ],
      "Effect": "Allow",
      "Resource": "*",
      "Sid": "Reads"
    },
    {
      "Action": "ssm:GetParameter",
      "Effect": "Allow",
      "Resource": "arn:aws:ssm:us-east-1::parameter/aws/service/*",
      "Sid": "ReadPublicAmiIds"
    },
    {
      "Action": "iam:PassRole",
      "Condition": {
        "StringEquals": {
          "iam:PassedToService": "ec2.amazonaws.com"
        }
      },
      "Effect": "Allow",
      "Resource": "arn:aws:iam::111122223333:role/artie-acme-karpenter-node",
      "Sid": "PassNodeRole"
    },
    {
      "Action": "iam:GetInstanceProfile",
      "Effect": "Allow",
      "Resource": "arn:aws:iam::111122223333:instance-profile/*",
      "Sid": "ReadInstanceProfiles"
    },
    {
      "Action": "eks:DescribeCluster",
      "Effect": "Allow",
      "Resource": "arn:aws:eks:us-east-1:111122223333:cluster/artie-acme",
      "Sid": "ReadCluster"
    }
  ],
  "Version": "2012-10-17"
}
```

</details>

<details>
<summary>Permissions boundary</summary>

#### artie-acme-boundary · permissions boundary

```json
{
  "Statement": [
    {
      "Action": [
        "pricing:GetProducts",
        "iam:ListInstanceProfiles",
        "iam:GetInstanceProfile",
        "elasticfilesystem:TagResource",
        "elasticfilesystem:Describe*",
        "elasticfilesystem:DeleteAccessPoint",
        "eks:DescribeCluster",
        "ecr:Get*",
        "ecr:BatchGetImage",
        "ecr:BatchCheckLayerAvailability",
        "ec2:UnassignPrivateIpAddresses",
        "ec2:TerminateInstances",
        "ec2:RunInstances",
        "ec2:RebootInstances",
        "ec2:ModifyVolume",
        "ec2:ModifyNetworkInterfaceAttribute",
        "ec2:DetachVolume",
        "ec2:DetachNetworkInterface",
        "ec2:Describe*",
        "ec2:DeleteVolume",
        "ec2:DeleteNetworkInterface",
        "ec2:DeleteLaunchTemplate",
        "ec2:CreateVolume",
        "ec2:CreateTags",
        "ec2:CreateNetworkInterface",
        "ec2:CreateLaunchTemplate",
        "ec2:CreateFleet",
        "ec2:AttachVolume",
        "ec2:AttachNetworkInterface",
        "ec2:AssignPrivateIpAddresses",
        "ec2:AssignIpv6Addresses"
      ],
      "Effect": "Allow",
      "Resource": "*",
      "Sid": "ActionsInUse"
    },
    {
      "Action": "elasticfilesystem:CreateAccessPoint",
      "Effect": "Allow",
      "Resource": "arn:aws:elasticfilesystem:us-east-1:111122223333:file-system/fs-1",
      "Sid": "AccessPointsOnlyOnThisFileSystem"
    },
    {
      "Action": "ssm:GetParameter",
      "Effect": "Allow",
      "Resource": "arn:aws:ssm:us-east-1::parameter/aws/service/*",
      "Sid": "ReadPublicAmiIds"
    },
    {
      "Action": [
        "s3:PutObject",
        "s3:ListBucket",
        "s3:GetObject",
        "s3:DeleteObject",
        "s3:AbortMultipartUpload"
      ],
      "Effect": "Allow",
      "Resource": [
        "arn:aws:s3:::artie-kts-artie-acme-us-east-1/*",
        "arn:aws:s3:::artie-kts-artie-acme-us-east-1"
      ],
      "Sid": "ArtieBuckets"
    },
    {
      "Action": "iam:PassRole",
      "Effect": "Allow",
      "Resource": "arn:aws:iam::111122223333:role/artie-acme-karpenter-node",
      "Sid": "PassOnlyTheNodeRole"
    },
    {
      "Action": [
        "ec2:TerminateInstances",
        "ec2:RebootInstances",
        "ec2:ModifyVolume",
        "ec2:DetachVolume",
        "ec2:DetachNetworkInterface",
        "ec2:DeleteVolume",
        "ec2:AttachVolume",
        "ec2:AttachNetworkInterface"
      ],
      "Condition": {
        "StringNotEquals": {
          "aws:ResourceTag/kubernetes.io/cluster/artie-acme": "owned"
        }
      },
      "Effect": "Deny",
      "Resource": [
        "arn:aws:ec2:us-east-1:111122223333:volume/*",
        "arn:aws:ec2:us-east-1:111122223333:instance/*"
      ],
      "Sid": "OnlyThisClustersDisksAndInstances"
    },
    {
      "Action": [
        "ec2:UnassignPrivateIpAddresses",
        "ec2:RunInstances",
        "ec2:ModifyNetworkInterfaceAttribute",
        "ec2:DetachNetworkInterface",
        "ec2:DeleteNetworkInterface",
        "ec2:AttachNetworkInterface",
        "ec2:AssignPrivateIpAddresses",
        "ec2:AssignIpv6Addresses"
      ],
      "Condition": {
        "ArnNotEquals": {
          "ec2:Subnet": [
            "arn:aws:ec2:us-east-1:111122223333:subnet/subnet-a",
            "arn:aws:ec2:us-east-1:111122223333:subnet/subnet-b"
          ]
        }
      },
      "Effect": "Deny",
      "Resource": "arn:aws:ec2:us-east-1:111122223333:network-interface/*",
      "Sid": "OnlyNetworkInterfacesInTheseSubnets"
    },
    {
      "Action": "ec2:CreateNetworkInterface",
      "Condition": {
        "StringNotEquals": {
          "ec2:SubnetID": [
            "subnet-a",
            "subnet-b"
          ]
        }
      },
      "Effect": "Deny",
      "Resource": "arn:aws:ec2:us-east-1:111122223333:subnet/*",
      "Sid": "CreateNetworkInterfacesOnlyInTheseSubnets"
    },
    {
      "Action": "ec2:CreateTags",
      "Condition": {
        "ArnNotEquals": {
          "ec2:Subnet": [
            "arn:aws:ec2:us-east-1:111122223333:subnet/subnet-a",
            "arn:aws:ec2:us-east-1:111122223333:subnet/subnet-b"
          ]
        },
        "Null": {
          "ec2:Subnet": "false"
        }
      },
      "Effect": "Deny",
      "Resource": "arn:aws:ec2:us-east-1:111122223333:network-interface/*",
      "Sid": "TagNetworkInterfacesOnlyInTheseSubnets"
    },
    {
      "Action": [
        "elasticfilesystem:*",
        "ec2:*"
      ],
      "Condition": {
        "StringNotEquals": {
          "aws:RequestedRegion": "us-east-1"
        }
      },
      "Effect": "Deny",
      "Resource": "*",
      "Sid": "OnlyThisRegion"
    },
    {
      "Action": "ec2:CreateVolume",
      "Effect": "Deny",
      "Resource": "arn:aws:ec2:*::snapshot/*",
      "Sid": "NoDisksFromSnapshots"
    },
    {
      "Action": [
        "ecr:GetDownloadUrlForLayer",
        "ecr:BatchGetImage",
        "ecr:BatchCheckLayerAvailability"
      ],
      "Effect": "Deny",
      "Resource": "arn:aws:ecr:*:111122223333:repository/*",
      "Sid": "NoImagesFromThisAccount"
    },
    {
      "Action": [
        "elasticfilesystem:TagResource",
        "elasticfilesystem:CreateAccessPoint"
      ],
      "Condition": {
        "StringNotEquals": {
          "aws:RequestTag/eks:eks-cluster-name": "artie-acme"
        }
      },
      "Effect": "Deny",
      "Resource": "*",
      "Sid": "OnlyThisClustersAccessPoints"
    },
    {
      "Action": "elasticfilesystem:TagResource",
      "Condition": {
        "StringNotEquals": {
          "elasticfilesystem:CreateAction": "CreateAccessPoint"
        }
      },
      "Effect": "Deny",
      "Resource": "*",
      "Sid": "TagAccessPointsOnlyAtCreation"
    },
    {
      "Action": "elasticfilesystem:DeleteAccessPoint",
      "Condition": {
        "StringNotEquals": {
          "aws:ResourceTag/eks:eks-cluster-name": "artie-acme"
        }
      },
      "Effect": "Deny",
      "Resource": "*",
      "Sid": "DeleteOnlyThisClustersAccessPoints"
    }
  ],
  "Version": "2012-10-17"
}
```

</details>

<details>
<summary>Optional · Customer-managed node groups (artie_can_create_nodegroups = false)</summary>

**Customer-managed node groups (artie_can_create_nodegroups = false)**

From **artie-acme-artie-deploy · artie-deploy**, remove `Nodegroups`, `PassNodeRoleToEks`.

</details>

<details>
<summary>Optional · PrivateLink (enable_privatelink = true)</summary>

**PrivateLink (enable_privatelink = true)**

#### artie-acme-artie-deploy · privatelink

```json
{
  "Statement": [
    {
      "Action": "ec2:DescribeVpcEndpoints",
      "Effect": "Allow",
      "Resource": "*",
      "Sid": "ReadEndpoints"
    },
    {
      "Action": "ec2:CreateVpcEndpoint",
      "Effect": "Allow",
      "Resource": [
        "arn:aws:ec2:us-east-1:111122223333:vpc/vpc-1",
        "arn:aws:ec2:us-east-1:111122223333:subnet/subnet-b",
        "arn:aws:ec2:us-east-1:111122223333:subnet/subnet-a",
        "arn:aws:ec2:us-east-1:111122223333:security-group/sg-cluster"
      ],
      "Sid": "CreateEndpointsOnlyInThisNetwork"
    },
    {
      "Action": "ec2:CreateVpcEndpoint",
      "Condition": {
        "StringEquals": {
          "aws:RequestTag/ArtieVpcId": "vpc-1",
          "aws:RequestTag/ManagedBy": "artie-dashboard"
        },
        "StringLike": {
          "ec2:VpceServiceName": "com.amazonaws.vpce.*"
        }
      },
      "Effect": "Allow",
      "Resource": "arn:aws:ec2:us-east-1:111122223333:vpc-endpoint/*",
      "Sid": "CreateOnlyTaggedEndpoints"
    },
    {
      "Action": "ec2:CreateTags",
      "Condition": {
        "StringEquals": {
          "ec2:CreateAction": "CreateVpcEndpoint"
        }
      },
      "Effect": "Allow",
      "Resource": "arn:aws:ec2:us-east-1:111122223333:vpc-endpoint/*",
      "Sid": "TagEndpointsOnlyAtCreation"
    },
    {
      "Action": "ec2:DeleteVpcEndpoints",
      "Condition": {
        "StringEquals": {
          "aws:ResourceTag/ManagedBy": "artie-dashboard"
        },
        "StringEqualsIfExists": {
          "aws:ResourceTag/ArtieVpcId": "vpc-1"
        }
      },
      "Effect": "Allow",
      "Resource": "arn:aws:ec2:us-east-1:111122223333:vpc-endpoint/*",
      "Sid": "DeleteOnlyArtieEndpoints"
    },
    {
      "Action": "vpce:AllowMultiRegion",
      "Effect": "Allow",
      "Resource": "*",
      "Sid": "ReachServicesInOtherRegions"
    }
  ],
  "Version": "2012-10-17"
}
```

</details>

<details>
<summary>Optional · Redshift staging (enable_redshift_staging = true)</summary>

**Redshift staging (enable_redshift_staging = true)**

#### artie-acme-redshift-staging · trust policy

```json
{
  "Statement": [
    {
      "Action": "sts:AssumeRole",
      "Condition": {
        "StringEquals": {
          "sts:ExternalId": "fedcba9876543210"
        }
      },
      "Effect": "Allow",
      "Principal": {
        "AWS": "arn:aws:iam::444455556666:user/artie"
      }
    }
  ],
  "Version": "2012-10-17"
}
```

#### artie-acme-redshift-staging · redshift-staging

```json
{
  "Statement": [
    {
      "Action": "s3:ListBucket",
      "Effect": "Allow",
      "Resource": "arn:aws:s3:::artie-rs-artie-acme-us-east-1"
    },
    {
      "Action": [
        "s3:PutObject",
        "s3:GetObject"
      ],
      "Effect": "Allow",
      "Resource": "arn:aws:s3:::artie-rs-artie-acme-us-east-1/*"
    }
  ],
  "Version": "2012-10-17"
}
```

</details>

<details>
<summary>Optional · Customer-managed disk key (ebs_kms_key_arn)</summary>

**Customer-managed disk key (ebs_kms_key_arn)**

#### artie-acme-boundary · permissions boundary · add these statements

```json
[
  {
    "Action": [
      "kms:ReEncrypt*",
      "kms:GenerateDataKey*",
      "kms:Encrypt",
      "kms:DescribeKey",
      "kms:Decrypt",
      "kms:CreateGrant"
    ],
    "Effect": "Allow",
    "Resource": "arn:aws:kms:us-east-1:111122223333:key/disks",
    "Sid": "OneKey"
  }
]
```

#### artie-acme-ebs-csi-driver · ebs-kms

```json
{
  "Statement": [
    {
      "Action": [
        "kms:ReEncrypt*",
        "kms:GenerateDataKey*",
        "kms:Encrypt",
        "kms:DescribeKey",
        "kms:Decrypt"
      ],
      "Condition": {
        "StringEquals": {
          "kms:ViaService": "ec2.us-east-1.amazonaws.com"
        }
      },
      "Effect": "Allow",
      "Resource": "arn:aws:kms:us-east-1:111122223333:key/disks",
      "Sid": "DisksOnOneKey"
    },
    {
      "Action": "kms:CreateGrant",
      "Condition": {
        "Bool": {
          "kms:GrantIsForAWSResource": "true"
        },
        "StringEquals": {
          "kms:ViaService": "ec2.us-east-1.amazonaws.com"
        }
      },
      "Effect": "Allow",
      "Resource": "arn:aws:kms:us-east-1:111122223333:key/disks",
      "Sid": "GrantsOnlyForDisks"
    }
  ],
  "Version": "2012-10-17"
}
```

#### artie-acme-karpenter-controller · ebs-kms

```json
{
  "Statement": [
    {
      "Action": [
        "kms:ReEncrypt*",
        "kms:GenerateDataKey*",
        "kms:Encrypt",
        "kms:DescribeKey",
        "kms:Decrypt"
      ],
      "Condition": {
        "StringEquals": {
          "kms:ViaService": "ec2.us-east-1.amazonaws.com"
        }
      },
      "Effect": "Allow",
      "Resource": "arn:aws:kms:us-east-1:111122223333:key/disks",
      "Sid": "DisksOnOneKey"
    },
    {
      "Action": "kms:CreateGrant",
      "Condition": {
        "Bool": {
          "kms:GrantIsForAWSResource": "true"
        },
        "StringEquals": {
          "kms:ViaService": "ec2.us-east-1.amazonaws.com"
        }
      },
      "Effect": "Allow",
      "Resource": "arn:aws:kms:us-east-1:111122223333:key/disks",
      "Sid": "GrantsOnlyForDisks"
    }
  ],
  "Version": "2012-10-17"
}
```

</details>

<details>
<summary>Optional · Private container images (image_repositories)</summary>

**Private container images (image_repositories)**

From **artie-acme-boundary · permissions boundary**, remove `NoImagesFromThisAccount`.

#### artie-acme-boundary · permissions boundary · add these statements

```json
[
  {
    "Action": [
      "ecr:GetDownloadUrlForLayer",
      "ecr:BatchGetImage",
      "ecr:BatchCheckLayerAvailability"
    ],
    "Condition": {
      "StringEquals": {
        "aws:ResourceAccount": "111122223333"
      }
    },
    "Effect": "Deny",
    "NotResource": [
      "arn:aws:ecr:us-east-1:111122223333:repository/mirror/reader",
      "arn:aws:ecr:us-east-1:111122223333:repository/artie/*"
    ],
    "Sid": "NoImagesFromThisAccount"
  }
]
```

</details>

<details>
<summary>Optional · Claim check buckets (claim_check_buckets)</summary>

**Claim check buckets (claim_check_buckets)**

From **artie-acme-boundary · permissions boundary**, remove `ArtieBuckets`.

#### artie-acme-boundary · permissions boundary · add these statements

```json
[
  {
    "Action": [
      "s3:PutObject",
      "s3:ListBucket",
      "s3:GetObject",
      "s3:DeleteObject",
      "s3:AbortMultipartUpload"
    ],
    "Effect": "Allow",
    "Resource": [
      "arn:aws:s3:::artie-kts-artie-acme-us-east-1/*",
      "arn:aws:s3:::artie-kts-artie-acme-us-east-1",
      "arn:aws:s3:::artie-cc-example-us-east-1/*",
      "arn:aws:s3:::artie-cc-example-us-east-1"
    ],
    "Sid": "ArtieBuckets"
  }
]
```

From **artie-acme-artie-deploy · artie-deploy**, remove `ArtieBuckets`.

#### artie-acme-artie-deploy · artie-deploy · add these statements

```json
[
  {
    "Action": [
      "s3:UntagResource",
      "s3:TagResource",
      "s3:PutLifecycleConfiguration",
      "s3:PutEncryptionConfiguration",
      "s3:PutBucketVersioning",
      "s3:PutBucketTagging",
      "s3:PutBucketPublicAccessBlock",
      "s3:ListTagsForResource",
      "s3:ListBucket*",
      "s3:GetBucket*",
      "s3:Get*Configuration",
      "s3:DeleteBucket",
      "s3:CreateBucket"
    ],
    "Effect": "Allow",
    "Resource": [
      "arn:aws:s3:::artie-kts-artie-acme-us-east-1",
      "arn:aws:s3:::artie-cc-example-us-east-1"
    ],
    "Sid": "ArtieBuckets"
  }
]
```

</details>

<details>
<summary>Optional · Systems Manager on the nodes (enable_node_ssm)</summary>

**Systems Manager on the nodes (enable_node_ssm)**

#### Role and cluster configuration

```json
{
  "AWS-managed policies": {
    "artie-acme-cluster": [
      "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
    ],
    "artie-acme-ebs-csi-driver": [
      "arn:aws:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy"
    ],
    "artie-acme-efs-csi-driver": [
      "arn:aws:iam::aws:policy/service-role/AmazonEFSCSIDriverPolicy"
    ],
    "artie-acme-karpenter-node": [
      "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly",
      "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy",
      "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy",
      "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
    ],
    "artie-acme-node": [
      "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly",
      "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy",
      "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy",
      "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
    ]
  },
  "Permissions boundaries": {
    "artie-acme-ebs-csi-driver": "arn:aws:iam::111122223333:policy/artie-acme-boundary",
    "artie-acme-efs-csi-driver": "arn:aws:iam::111122223333:policy/artie-acme-boundary",
    "artie-acme-karpenter-controller": "arn:aws:iam::111122223333:policy/artie-acme-boundary",
    "artie-acme-karpenter-node": "arn:aws:iam::111122223333:policy/artie-acme-boundary",
    "artie-acme-node": "arn:aws:iam::111122223333:policy/artie-acme-boundary",
    "artie-acme-us-east-1-kts": "arn:aws:iam::111122223333:policy/artie-acme-boundary"
  },
  "aws_eks_access_entry.artie": {
    "cluster_name": "artie-acme",
    "kubernetes_groups": [],
    "principal_arn": "arn:aws:iam::111122223333:role/artie-acme-artie-deploy"
  },
  "aws_eks_access_entry.karpenter_node": {
    "cluster_name": "artie-acme",
    "kubernetes_groups": [],
    "principal_arn": "arn:aws:iam::111122223333:role/artie-acme-karpenter-node",
    "type": "EC2_LINUX"
  },
  "aws_eks_access_policy_association.artie": {
    "access_scope": [
      {
        "namespaces": null,
        "type": "cluster"
      }
    ],
    "policy_arn": "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy",
    "principal_arn": "arn:aws:iam::111122223333:role/artie-acme-artie-deploy"
  },
  "aws_iam_instance_profile.karpenter_node": {
    "name": "artie-acme-karpenter-node",
    "role": "artie-acme-karpenter-node"
  },
  "aws_iam_openid_connect_provider.cluster": {
    "client_id_list": [
      "sts.amazonaws.com"
    ],
    "url": "https://oidc.example/id/X"
  },
  "aws_iam_service_linked_role.nodegroup[0]": {
    "aws_service_name": "eks-nodegroup.amazonaws.com"
  }
}
```

#### artie-acme-boundary · permissions boundary · add these statements

```json
[
  {
    "Action": [
      "ssmmessages:OpenDataChannel",
      "ssmmessages:OpenControlChannel",
      "ssmmessages:CreateDataChannel",
      "ssmmessages:CreateControlChannel",
      "ssm:UpdateInstanceInformation",
      "ssm:UpdateInstanceAssociationStatus",
      "ssm:UpdateAssociationStatus",
      "ssm:PutInventory",
      "ssm:PutConfigurePackageResult",
      "ssm:PutComplianceItems",
      "ssm:ListInstanceAssociations",
      "ssm:ListAssociations",
      "ssm:GetManifest",
      "ssm:GetDocument",
      "ssm:GetDeployablePatchSnapshotForInstance",
      "ssm:DescribeDocument",
      "ssm:DescribeAssociation",
      "ec2messages:SendReply",
      "ec2messages:GetMessages",
      "ec2messages:GetEndpoint",
      "ec2messages:FailMessage",
      "ec2messages:DeleteMessage",
      "ec2messages:AcknowledgeMessage"
    ],
    "Effect": "Allow",
    "Resource": "*",
    "Sid": "SystemsManagerAgent"
  }
]
```

</details>

<!-- END GENERATED IAM -->

CI updates this section on pull requests from this repository. For a fork or a local preview, run `terraform init` and `python3 tools/iam.py` from the module root. The generator uses offline tests.
