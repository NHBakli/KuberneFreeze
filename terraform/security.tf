# Nodes: free traffic between nodes (API, kubelet, flannel VXLAN), no inbound from outside.
resource "aws_security_group" "nodes" {
  name        = "${local.name}-nodes"
  description = "Kubernetes nodes"
  vpc_id      = aws_vpc.main.id

  tags = { Name = "${local.name}-nodes" }
}

resource "aws_vpc_security_group_ingress_rule" "nodes_internal" {
  security_group_id            = aws_security_group.nodes.id
  description                  = "All traffic between cluster nodes"
  ip_protocol                  = "-1"
  referenced_security_group_id = aws_security_group.nodes.id
}

resource "aws_vpc_security_group_egress_rule" "nodes_all" {
  security_group_id = aws_security_group.nodes.id
  description       = "Internet access (packages, images, Let's Encrypt)"
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

# Entry point: only kube-1 exposes HTTP/HTTPS (Traefik NodePort 80/443).
resource "aws_security_group" "ingress" {
  name        = "${local.name}-ingress"
  description = "Public HTTP/HTTPS on the entry node"
  vpc_id      = aws_vpc.main.id

  tags = { Name = "${local.name}-ingress" }
}

resource "aws_vpc_security_group_ingress_rule" "ingress_web" {
  for_each = toset(["80", "443"])

  security_group_id = aws_security_group.ingress.id
  description       = "Public port ${each.value}"
  ip_protocol       = "tcp"
  from_port         = tonumber(each.value)
  to_port           = tonumber(each.value)
  cidr_ipv4         = "0.0.0.0/0"
}

# EFS: NFS from the nodes only.
resource "aws_security_group" "efs" {
  name        = "${local.name}-efs"
  description = "EFS mount target"
  vpc_id      = aws_vpc.main.id

  tags = { Name = "${local.name}-efs" }
}

resource "aws_vpc_security_group_ingress_rule" "efs_nfs" {
  security_group_id            = aws_security_group.efs.id
  description                  = "NFS from the cluster nodes"
  ip_protocol                  = "tcp"
  from_port                    = 2049
  to_port                      = 2049
  referenced_security_group_id = aws_security_group.nodes.id
}
