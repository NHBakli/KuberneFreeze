# Terraform writes the two files the rest of the project reads, so a new lab
# needs no copy-paste. For the school lab, write them by hand from the same templates.

locals {
  cluster_domain = "${replace(aws_eip.kube1.public_ip, ".", "-")}.sslip.io"
}

resource "local_file" "ansible_inventory" {
  filename        = "${path.module}/../ansible/inventories/${var.environment}/hosts.yml"
  file_permission = "0644"
  content = templatefile("${path.module}/templates/hosts.yml.tftpl", {
    region    = var.region
    cluster   = var.environment
    nodes     = aws_instance.node
    roles     = { for name, node in local.nodes : name => node.role }
    public_ip = aws_eip.kube1.public_ip
  })
}

resource "local_file" "cluster_config" {
  filename        = "${path.module}/../clusters/${var.environment}.yaml"
  file_permission = "0644"
  content = templatefile("${path.module}/templates/cluster.yaml.tftpl", {
    cluster        = var.environment
    cluster_domain = local.cluster_domain
    acme_email     = var.acme_email
    efs_server     = aws_efs_file_system.shared.dns_name
    repo_url       = var.gitops_repo_url
    app_registry   = var.app_registry
    app_repo_url   = var.app_repo_url
  })
}
