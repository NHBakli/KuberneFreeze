data "aws_ssm_parameter" "ubuntu_ami" {
  name = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

locals {
  nodes = {
    "kube-1" = { role = "server", public_entry = true }
    "kube-2" = { role = "agent", public_entry = false }
    "kube-3" = { role = "agent", public_entry = false }
  }
}

resource "aws_key_pair" "admin" {
  key_name   = "${local.name}-admin"
  public_key = file(pathexpand(var.ssh_public_key_path))
}

resource "aws_instance" "node" {
  for_each = local.nodes

  ami                  = data.aws_ssm_parameter.ubuntu_ami.value
  instance_type        = var.instance_type
  subnet_id            = aws_subnet.public.id
  iam_instance_profile = aws_iam_instance_profile.node.name
  key_name             = aws_key_pair.admin.key_name

  vpc_security_group_ids = concat(
    [aws_security_group.nodes.id],
    each.value.public_entry ? [aws_security_group.ingress.id] : [],
  )

  metadata_options {
    http_tokens   = "required"
    http_endpoint = "enabled"
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = var.root_volume_size
    encrypted   = true
  }

  tags = {
    Name = each.key
    Role = each.value.role
  }

  lifecycle {
    # A newer AMI must not recreate the nodes; upgrades go through Ansible.
    ignore_changes = [ami]
  }
}

# Stable public IP for the entry node: hostnames (sslip.io) and TLS
# certificates stay valid across the nightly shutdowns.
resource "aws_eip" "kube1" {
  domain   = "vpc"
  instance = aws_instance.node["kube-1"].id

  tags = { Name = "${local.name}-kube-1" }
}
