output "alb_dns_name" {
  description = "Nom DNS public de l'ALB."
  value       = aws_lb.web.dns_name
}

output "target_group_arn" {
  description = "ARN du target group."
  value       = aws_lb_target_group.web.arn
}

output "asg_name" {
  description = "Nom de l'Auto Scaling Group."
  value       = aws_autoscaling_group.web.name
}

output "alb_security_group_id" {
  description = "ID du Security Group de l'ALB."
  value       = aws_security_group.alb.id
}

output "web_security_group_id" {
  description = "ID du Security Group des instances."
  value       = aws_security_group.web.id
}
