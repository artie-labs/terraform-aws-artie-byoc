# Artie BYOC on AWS

This Terraform module creates the resources that [Artie](https://www.artie.com) needs in your AWS account. You apply it. Artie does not get permission to create or change IAM roles.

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
