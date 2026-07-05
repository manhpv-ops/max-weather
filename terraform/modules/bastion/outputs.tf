output "instance_id" {
  description = "Use with: aws ssm start-session --target <id>"
  value       = aws_instance.this.id
}

output "iam_role_arn" {
  description = "Principal to grant an EKS access entry (cluster admin)"
  value       = aws_iam_role.this.arn
}

output "security_group_id" {
  value = aws_security_group.this.id
}

output "private_ip" {
  value = aws_instance.this.private_ip
}
