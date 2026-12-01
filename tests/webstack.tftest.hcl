# Extension « Tests de module » : terraform test avec un provider simulé.
# mock_provider remplace les appels à AWS par des valeurs factices :
# les tests tournent dans la CI sans aucun identifiant AWS et sans rien créer.
# Doc : https://developer.hashicorp.com/terraform/language/tests/mocking

mock_provider "aws" {
  mock_data "aws_region" {
    defaults = {
      region = "us-east-1"
    }
  }

  # Le provider valide le format des ARN et ID : on fournit des valeurs factices plausibles
  mock_resource "aws_lb" {
    defaults = {
      arn = "arn:aws:elasticloadbalancing:us-east-1:123456789012:loadbalancer/app/test/0123456789abcdef"
    }
  }

  mock_resource "aws_lb_target_group" {
    defaults = {
      arn = "arn:aws:elasticloadbalancing:us-east-1:123456789012:targetgroup/test/0123456789abcdef"
    }
  }

  mock_resource "aws_launch_template" {
    defaults = {
      id             = "lt-0123456789abcdef0"
      latest_version = 1
    }
  }
}

# ID distincts pour les deux SG : sinon le test « seulement depuis l'ALB » passerait même
# si la règle référençait par erreur le SG web lui-même.
override_resource {
  target = aws_security_group.alb
  values = {
    id = "sg-0aaaaaaaaaaaaaaa1"
  }
}

override_resource {
  target = aws_security_group.web
  values = {
    id = "sg-0bbbbbbbbbbbbbbb2"
  }
}

variables {
  project               = "novasphere"
  environment           = "dev"
  vpc_id                = "vpc-0123456789abcdef0"
  subnet_ids            = ["subnet-0aaaaaaaaaaaaaaa1", "subnet-0bbbbbbbbbbbbbbb2"]
  ami_id                = "ami-0123456789abcdef0"
  instance_profile_name = "LabInstanceProfile"
  secret_parameter_name = "/novasphere/dev/app_secret"
}

run "imdsv2_exige_et_asg_conforme" {
  command = apply

  assert {
    condition     = aws_launch_template.web.metadata_options[0].http_tokens == "required"
    error_message = "IMDSv2 doit être exigé sur le Launch Template."
  }

  assert {
    condition     = aws_autoscaling_group.web.health_check_type == "ELB"
    error_message = "L'ASG doit utiliser les health checks de l'ELB."
  }

  assert {
    condition     = aws_autoscaling_group.web.min_size >= 2
    error_message = "L'ASG doit avoir au moins 2 instances."
  }
}

run "instances_joignables_seulement_depuis_l_alb" {
  command = apply

  assert {
    condition     = aws_vpc_security_group_ingress_rule.web_from_alb.referenced_security_group_id == aws_security_group.alb.id
    error_message = "Le SG des instances ne doit accepter que le SG de l'ALB."
  }

  assert {
    condition     = aws_vpc_security_group_ingress_rule.web_from_alb.cidr_ipv4 == null
    error_message = "Aucune plage CIDR ne doit être ouverte vers les instances."
  }

  assert {
    condition     = aws_vpc_security_group_ingress_rule.web_from_alb.from_port != 22
    error_message = "Aucun port SSH sur les instances."
  }
}

# AWS refuse les accents et apostrophes dans les descriptions de SG et de règles :
# ce test l'attrape avant l'apply (erreur réellement rencontrée au premier déploiement).
run "descriptions_acceptees_par_aws" {
  command = plan

  assert {
    condition = alltrue([
      for d in [
        aws_security_group.alb.description,
        aws_security_group.web.description,
        aws_vpc_security_group_ingress_rule.alb_http.description,
        aws_vpc_security_group_egress_rule.alb_to_web.description,
        aws_vpc_security_group_ingress_rule.web_from_alb.description,
        aws_vpc_security_group_egress_rule.web_https.description,
      ] : can(regex("^[a-zA-Z0-9. _:/()#,@\\[\\]+=&;{}!$*-]{0,255}$", d))
    ])
    error_message = "Une description de SG contient un caractère refusé par AWS (accent, apostrophe...)."
  }
}

run "le_script_lit_le_secret_de_son_environnement" {
  command = plan

  variables {
    environment           = "prod"
    secret_parameter_name = "/novasphere/prod/app_secret"
  }

  assert {
    condition     = strcontains(base64decode(aws_launch_template.web.user_data), "PARAM_NAME=\"/novasphere/prod/app_secret\"")
    error_message = "Le script de démarrage doit lire le chemin du secret de son propre environnement."
  }

  assert {
    condition     = strcontains(base64decode(aws_launch_template.web.user_data), "ENVIRONMENT=\"prod\"")
    error_message = "Le script de démarrage doit connaître son environnement."
  }
}

run "environnement_inconnu_refuse" {
  command = plan

  variables {
    environment = "staging"
  }

  expect_failures = [var.environment]
}

run "un_seul_subnet_refuse" {
  command = plan

  variables {
    subnet_ids = ["subnet-0aaaaaaaaaaaaaaa1"]
  }

  expect_failures = [var.subnet_ids]
}

run "min_size_inferieur_a_2_refuse" {
  command = plan

  variables {
    min_size = 1
  }

  expect_failures = [var.min_size]
}
