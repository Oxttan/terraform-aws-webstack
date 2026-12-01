locals {
  name = "${var.project}-${var.environment}"
  tags = merge(var.tags, { Module = "terraform-aws-webstack" })
}

data "aws_region" "current" {}

# ---------------------------------------------------------------------------
# Security Groups
# Les règles sont des ressources séparées (aws_vpc_security_group_*_rule) :
# c'est la forme recommandée par le provider, et elle évite le cycle
# ALB -> web -> ALB qu'on aurait avec des blocs ingress/egress en ligne.
# Doc : https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/security_group
#
# Descriptions : AWS n'accepte que a-zA-Z0-9. _-:/()#,@[]+=&;{}!$*
# (ni accents ni apostrophes). Vérifié par tests/webstack.tftest.hcl.
# ---------------------------------------------------------------------------

resource "aws_security_group" "alb" {
  name_prefix = "${local.name}-alb-"
  description = "ALB ${local.name} : HTTP depuis Internet"
  vpc_id      = var.vpc_id
  tags        = merge(local.tags, { Name = "${local.name}-alb" })

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  security_group_id = aws_security_group.alb.id
  description       = "HTTP public vers ALB"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}

resource "aws_vpc_security_group_egress_rule" "alb_to_web" {
  security_group_id            = aws_security_group.alb.id
  description                  = "ALB vers instances web uniquement"
  referenced_security_group_id = aws_security_group.web.id
  ip_protocol                  = "tcp"
  from_port                    = var.app_port
  to_port                      = var.app_port
}

resource "aws_security_group" "web" {
  name_prefix = "${local.name}-web-"
  description = "Instances ${local.name} : trafic depuis ALB uniquement, pas de SSH"
  vpc_id      = var.vpc_id
  tags        = merge(local.tags, { Name = "${local.name}-web" })

  lifecycle {
    create_before_destroy = true
  }
}

# Seule règle entrante des instances : depuis le SG de l'ALB. Pas de port 22.
resource "aws_vpc_security_group_ingress_rule" "web_from_alb" {
  security_group_id            = aws_security_group.web.id
  description                  = "HTTP depuis ALB uniquement"
  referenced_security_group_id = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = var.app_port
  to_port                      = var.app_port
}

# Sortie HTTPS : dépôts dnf d'Amazon Linux, API SSM (Parameter Store + Session Manager).
# Pas de NAT Gateway : les instances sont en subnet public avec IP publique.
resource "aws_vpc_security_group_egress_rule" "web_https" {
  security_group_id = aws_security_group.web.id
  description       = "HTTPS sortant (dnf, SSM)"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

# ---------------------------------------------------------------------------
# Launch Template
# ---------------------------------------------------------------------------

resource "aws_launch_template" "web" {
  name_prefix            = "${local.name}-"
  description            = "Instances web ${local.name}"
  image_id               = var.ami_id
  instance_type          = var.instance_type
  update_default_version = true

  iam_instance_profile {
    name = var.instance_profile_name
  }

  # IMDSv2 exigé : sans jeton de session, le service de métadonnées refuse de répondre.
  # Doc : https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/configuring-instance-metadata-service.html
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  network_interfaces {
    associate_public_ip_address = true # pas de NAT : l'IP publique sert aux sorties dnf/SSM
    security_groups             = [aws_security_group.web.id]
    delete_on_termination       = true
  }

  block_device_mappings {
    device_name = "/dev/xvda"
    ebs {
      volume_size           = 8
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }

  # Le script reçoit le NOM de l'environnement et le CHEMIN du secret, jamais sa valeur.
  user_data = base64encode(templatefile("${path.module}/bootstrap.sh", {
    environment           = var.environment
    secret_parameter_name = var.secret_parameter_name
    region                = data.aws_region.current.region
    page_message          = var.page_message
    app_port              = var.app_port
  }))

  tag_specifications {
    resource_type = "instance"
    tags          = merge(local.tags, { Name = "${local.name}-web" })
  }

  tag_specifications {
    resource_type = "volume"
    tags          = merge(local.tags, { Name = "${local.name}-web" })
  }

  tags = local.tags
}

# ---------------------------------------------------------------------------
# Application Load Balancer
# ---------------------------------------------------------------------------

resource "aws_lb" "web" {
  name                       = "${local.name}-alb"
  load_balancer_type         = "application"
  internal                   = false
  security_groups            = [aws_security_group.alb.id]
  subnets                    = var.subnet_ids
  drop_invalid_header_fields = true
  tags                       = local.tags
}

resource "aws_lb_target_group" "web" {
  name                 = "${local.name}-tg"
  port                 = var.app_port
  protocol             = "HTTP"
  vpc_id               = var.vpc_id
  target_type          = "instance"
  deregistration_delay = 30

  health_check {
    path                = "/"
    matcher             = "200"
    interval            = 15
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }

  tags = local.tags
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.web.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web.arn
  }

  tags = local.tags
}

# ---------------------------------------------------------------------------
# Auto Scaling Group
# ---------------------------------------------------------------------------

resource "aws_autoscaling_group" "web" {
  name                      = local.name
  vpc_zone_identifier       = var.subnet_ids
  target_group_arns         = [aws_lb_target_group.web.arn]
  min_size                  = var.min_size
  max_size                  = var.max_size
  desired_capacity          = coalesce(var.desired_capacity, var.min_size)
  health_check_type         = "ELB" # une instance que l'ALB juge malade est remplacée
  health_check_grace_period = 120

  launch_template {
    id      = aws_launch_template.web.id
    version = aws_launch_template.web.latest_version
  }

  # Toute nouvelle version du Launch Template (ex. page_message modifié)
  # remplace les instances progressivement, sans coupure.
  instance_refresh {
    strategy = "Rolling"
    preferences {
      min_healthy_percentage = 50
    }
  }

  dynamic "tag" {
    for_each = merge(local.tags, { Name = "${local.name}-web" })
    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = true
    }
  }
}
