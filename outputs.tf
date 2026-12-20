# The common keys are the same in every cloud. Values that only one cloud has are in cloud_specific.
output "send_to_artie" {
  description = "Send these values to Artie."
  value = {
    cloud           = "aws"
    account         = local.account_id
    region          = local.region
    cluster_name    = aws_eks_cluster.cluster.name
    deploy_identity = aws_iam_role.deploy.arn
    state_bucket    = aws_s3_bucket.state.bucket
    pod_identities  = { for name, role in aws_iam_role.pod : name => role.arn }
    cloud_specific = {
      node_role_arn              = aws_iam_role.service["node"].arn
      karpenter_instance_profile = aws_iam_instance_profile.karpenter_node.name
      # Use this ID in the Karpenter EC2NodeClass.
      cluster_security_group_id = aws_eks_cluster.cluster.vpc_config[0].cluster_security_group_id
      file_system_id            = aws_efs_file_system.artie.id
      # Null when enable_redshift_staging is false.
      redshift_staging = var.enable_redshift_staging ? {
        bucket   = aws_s3_bucket.redshift_staging[0].bucket
        role_arn = aws_iam_role.redshift_staging[0].arn
      } : null
    }
  }
}
