variable "region" {
  type        = string
  description = "AWS region hosting the lab."
  default     = "eu-west-3"
}

variable "project" {
  type        = string
  description = "Project name, used as a prefix for resource names."
  default     = "kube"
}

variable "environment" {
  type        = string
  description = "Cluster name. Must match a file in clusters/ and an Ansible inventory."
  default     = "aws-perso"
}

variable "instance_type" {
  type        = string
  description = "EC2 instance type for the three nodes."
  default     = "t3.medium"
}

variable "root_volume_size" {
  type        = number
  description = "Root EBS volume size in GiB."
  default     = 30

  validation {
    condition     = var.root_volume_size >= 20
    error_message = "Root volume must be at least 20 GiB (images, local-path volumes)."
  }
}

variable "vpc_cidr" {
  type        = string
  description = "VPC CIDR. Must not overlap the k3s pod (10.42.0.0/16) and service (10.43.0.0/16) ranges."
  default     = "10.0.0.0/16"

  validation {
    condition     = !contains(["10.42.0.0/16", "10.43.0.0/16"], var.vpc_cidr)
    error_message = "The VPC CIDR overlaps the k3s cluster or service CIDR."
  }
}

variable "ssh_public_key_path" {
  type        = string
  description = "Public key installed for the ubuntu user. Ansible reaches the nodes with SSH tunnelled through SSM."
  default     = "~/.ssh/id_ed25519.pub"
}

variable "acme_email" {
  type        = string
  description = "Email registered with Let's Encrypt."
}

variable "gitops_repo_url" {
  type        = string
  description = "URL of the kube-infra Git repository read by ArgoCD."
  default     = "https://example.invalid/kube-infra.git"
}

variable "app_registry" {
  type        = string
  description = "Registry prefix allowed for application images (admission policy)."
  default     = "ghcr.io/"
}

variable "app_repo_url" {
  type        = string
  description = "URL of the kube-app Git repository read by ArgoCD."
  default     = "https://example.invalid/kube-app.git"

  validation {
    condition     = can(regex("^https://", var.app_repo_url))
    error_message = "app_repo_url must be an https:// Git URL."
  }
}

variable "nightly_stop" {
  type = object({
    enabled  = bool
    schedule = string
    timezone = string
  })
  description = "Stop the instances every evening, like the school lab does, to save credits."
  default = {
    enabled  = true
    schedule = "cron(0 20 * * ? *)"
    timezone = "Europe/Paris"
  }
}
