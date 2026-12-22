# Changelog

## 1.1.0

- PrivateLink: each new endpoint must have the tag `ArtieVpcId` with the ID of this cluster's VPC. Artie can delete only endpoints that have this tag. In 1.0.0, an Artie cluster in another VPC of the same account was able to delete them. Artie cannot add tags to an endpoint after it creates it. If Artie created endpoints with 1.0.0, add the tag to them yourself, or Artie cannot delete them:

  ```
  aws ec2 create-tags --resources <endpoint ID> --tags Key=ArtieVpcId,Value=<VPC ID>
  ```

- `image_repositories` accepts a prefix that ends with `/*`, for example `artie/*`. In 1.0.0, each repository needed its own entry. A long list made the permissions boundary too large for AWS.

## 1.0.0

First release.
