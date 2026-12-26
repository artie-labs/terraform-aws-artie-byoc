variable "cluster_name" {
  type        = string
  description = "EKS cluster name. Every role, bucket and file system name starts with or contains it."

  validation {
    condition     = can(regex("^[a-z]([a-z0-9-]{0,36}[a-z0-9])?$", var.cluster_name))
    error_message = "cluster_name must start with a letter, use only lowercase letters, digits and hyphens, not end with a hyphen, and have at most 38 characters."
  }
}

variable "kubernetes_version" {
  type = string
}

variable "subnet_ids" {
  type        = list(string)
  description = "Private subnets for the cluster, its nodes and its file system. Use at least two availability zones, with one subnet in each."
}

variable "load_balancer_subnet_ids" {
  type        = list(string)
  description = "Public subnets for the load balancer that Artie's control plane calls. Use the same availability zones."
}

variable "create_nodegroup_service_linked_role" {
  type        = bool
  default     = true
  description = "Create the AWS service-linked role for EKS nodegroups. Set to false if the account already has it."
}

variable "artie_principal_arn" {
  type        = string
  description = "The one Artie IAM identity that may assume the deploy role."
}

variable "external_id" {
  type        = string
  description = "External ID that Artie must send to assume the deploy role."

  validation {
    condition     = length(var.external_id) >= 16
    error_message = "external_id must have at least 16 characters."
  }
}

variable "artie_cidrs" {
  type        = list(string)
  description = "Artie control plane addresses that may reach the cluster API."
}

variable "artie_can_create_nodegroups" {
  type        = bool
  default     = true
  description = "Let Artie create and delete nodegroups in this cluster. AWS cannot limit these to some subnets of the VPC, so use a VPC only for Artie, or set this to false and create the nodegroup yourself."
}

variable "ebs_kms_key_arn" {
  type        = string
  default     = null
  description = "Customer-managed KMS key for node and pod disks. Leave null to use the AWS-managed key. If the same Terraform creates the key, also set use_ebs_kms_key to true."
}

variable "use_ebs_kms_key" {
  type        = bool
  default     = null
  description = "Set to true if the same Terraform creates the key in ebs_kms_key_arn. Without it, the first apply fails, and so does a second destroy after the key is gone. Leave null if the key already exists."
}

variable "force_destroy_state_bucket" {
  type        = bool
  default     = false
  nullable    = false
  description = "Run terraform destroy only after Artie confirms that its teardown is done: an early destroy removes Artie's access, even if it fails. Set this to true and apply before that destroy, so that it also deletes the state bucket with everything in it."
}

variable "claim_check_buckets" {
  type        = list(string)
  default     = []
  description = "Exact names of Artie claim check buckets (artie-cc-<data plane ID>-<region>). Artie gives the name when it turns on claim check."

  validation {
    condition     = alltrue([for b in var.claim_check_buckets : startswith(b, "artie-cc-")])
    error_message = "Each claim check bucket name must start with artie-cc-."
  }
}

variable "enable_privatelink" {
  type        = bool
  default     = false
  description = "Let Artie create and delete PrivateLink endpoints in the subnets and security group of this cluster."
}

variable "enable_redshift_staging" {
  type        = bool
  default     = false
  description = "Create the S3 bucket and the role that Artie needs to load data into Redshift. Also set redshift_staging_id."
}

variable "redshift_staging_id" {
  type        = string
  default     = ""
  nullable    = false
  description = "Random ID from Artie. AWS gives Artie the Redshift staging role only with this ID (an AWS external ID). It must be different from external_id."
}

variable "image_repositories" {
  type        = list(string)
  default     = []
  description = "Names of ECR repositories in this account and region that the nodes may pull images from. Use this if you mirror Artie's images. End a name with /* to allow every repository under it, for example artie/*."

  validation {
    condition     = alltrue([for r in var.image_repositories : can(regex("^[a-z0-9][a-z0-9._-]*(/[a-z0-9][a-z0-9._-]*)*(/\\*)?$", r))])
    error_message = "Each item must be a repository name, for example artie/reader, or a prefix that ends with /*, for example artie/*."
  }
}

# The inputs below are for a cluster that existed before this module. Leave them out for a new cluster.

variable "cluster_role_arn" {
  type        = string
  default     = null
  description = "ARN of the IAM role that an existing cluster already uses. AWS cannot change the role of a cluster. The module then does not create or change a cluster role. Leave null for a new cluster."

  validation {
    condition     = var.cluster_role_arn == null || can(regex("^arn:aws:iam::[0-9]{12}:role/[^*?]+$", var.cluster_role_arn))
    error_message = "cluster_role_arn must be the full ARN of one IAM role."
  }
}

variable "kafka_bucket_name" {
  type        = string
  default     = null
  description = "Exact name of an existing Kafka tiered storage bucket. Leave null to use artie-kts-<cluster>-<region>."

  validation {
    condition     = var.kafka_bucket_name == null || can(regex("^artie-[a-z0-9-]{1,57}$", var.kafka_bucket_name))
    error_message = "kafka_bucket_name must start with artie- and have only lowercase letters, digits and hyphens."
  }
}

variable "kafka_role_name" {
  type        = string
  default     = null
  description = "Exact name of an existing Kafka tiered storage role. Leave null to use <cluster>-<region>-kts."
}

variable "authentication_mode" {
  type        = string
  default     = "API"
  nullable    = false
  description = "How AWS identities sign in to the cluster. API uses EKS access entries only. Set to API_AND_CONFIG_MAP to keep the aws-auth ConfigMap working on an existing cluster. AWS cannot change API back."

  validation {
    condition     = contains(["API", "API_AND_CONFIG_MAP"], var.authentication_mode)
    error_message = "authentication_mode must be API or API_AND_CONFIG_MAP. Artie signs in with an access entry, so CONFIG_MAP does not work."
  }
}

variable "tag_subnets" {
  type        = bool
  default     = true
  nullable    = false
  description = "Tag the subnets so that load balancers find them. Set to false if you manage the subnet tags yourself. On an existing cluster, new tags can move load balancers to other subnets."
}

variable "enable_node_ssm" {
  type        = bool
  default     = false
  nullable    = false
  description = "Let the AWS Systems Manager agent run on the nodes, for example for your own security scanner. It cannot read Parameter Store."
}
