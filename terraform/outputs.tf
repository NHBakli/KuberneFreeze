output "kube1_public_ip" {
  description = "Stable public IP of the entry node."
  value       = aws_eip.kube1.public_ip
}

output "cluster_domain" {
  description = "Base domain for every exposed service."
  value       = local.cluster_domain
}

output "instance_ids" {
  description = "Instance IDs, used as SSM targets."
  value       = { for name, instance in aws_instance.node : name => instance.id }
}

output "private_ips" {
  description = "Stable private IPs of the nodes."
  value       = { for name, instance in aws_instance.node : name => instance.private_ip }
}

output "efs_dns_name" {
  description = "EFS DNS name used by the NFS StorageClass."
  value       = aws_efs_file_system.shared.dns_name
}
