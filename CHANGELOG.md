# Changelog

## 1.4.0

- `authentication_mode`: set it to `API_AND_CONFIG_MAP` to keep the `aws-auth` ConfigMap working on a cluster that already exists. The default is `API`, as before.
- If you leave the new setting out, the plan shows no changes.

## 1.3.0

- New settings to bring a cluster that Artie built before this module under the module, with no new cluster: `cluster_role_arn`, `kafka_bucket_name`, `kafka_role_name` and `tag_subnets`. See "Settings for a cluster that already exists" in the README.
- `enable_node_ssm`: lets the AWS Systems Manager agent run on the nodes. The default is `false`.
- If you leave the new settings out, the plan shows no changes.

## 1.2.1

- The README now lists the default IAM policies and shows which permissions each optional setting changes. This release does not change resources or permissions.

## 1.2.0

- `use_ebs_kms_key`: set it to `true` if the same Terraform creates your KMS key. Before, the first apply failed with "Invalid count argument". A second `terraform destroy` failed in the same way after the first one deleted the key.
- `force_destroy_state_bucket`: set it to `true` before you delete the module. Then `terraform destroy` also deletes the files in the state bucket. The default is `false`.
- `terraform destroy` now deletes the files in the Redshift staging bucket. If you use this bucket, the plan shows one change to it.
- `terraform destroy` now deletes the cluster before the state bucket. Run it only after Artie confirms that its teardown is done.
- The steps to delete the module have a new order. See "Delete" in the README.

## 1.1.0

- PrivateLink: each new endpoint must have the tag `ArtieVpcId` with the ID of this cluster's VPC. Artie cannot delete an endpoint that has a different VPC in this tag. In 1.0.0, an Artie cluster in another VPC of the same account was able to delete your endpoints. This protection works only when every Artie cluster in the account uses 1.1.0 or later. Endpoints from 1.0.0 have no `ArtieVpcId` tag, so any Artie cluster in the account can still delete them. To protect such an endpoint, ask Artie to make it again.
- `image_repositories` accepts a prefix that ends with `/*`, for example `artie/*`. In 1.0.0, each repository needed its own entry. A long list made the permissions boundary too large for AWS.

## 1.0.0

First release.
