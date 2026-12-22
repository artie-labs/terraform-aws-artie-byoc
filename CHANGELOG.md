# Changelog

## 1.1.0

- PrivateLink: each new endpoint must have the tag `ArtieVpcId` with the ID of this cluster's VPC. Artie cannot delete an endpoint that has a different VPC in this tag. In 1.0.0, an Artie cluster in another VPC of the same account was able to delete your endpoints. Endpoints from 1.0.0 have no `ArtieVpcId` tag, and Artie can still delete them.
- `image_repositories` accepts a prefix that ends with `/*`, for example `artie/*`. In 1.0.0, each repository needed its own entry. A long list made the permissions boundary too large for AWS.

## 1.0.0

First release.
