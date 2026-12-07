output "instance_id" {
  description = "ID of the EC2 instance"
  value       = aws_instance.bbms_server.id
}

output "public_ip" {
  description = "Elastic Public IP address of the EC2 instance"
  value       = local.use_existing_eip ? data.aws_eip.existing[0].public_ip : aws_eip.bbms_eip[0].public_ip
}

output "public_dns" {
  description = "Public DNS of the Elastic IP"
  value       = local.use_existing_eip ? data.aws_eip.existing[0].public_dns : aws_eip.bbms_eip[0].public_dns
}

