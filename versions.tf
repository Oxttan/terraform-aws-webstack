# Un module ne configure JAMAIS de provider (pas de bloc provider ici) :
# c'est l'appelant (envs/dev, envs/prod) qui fournit le provider aws et sa région.
# Doc : https://developer.hashicorp.com/terraform/language/modules/develop/providers
terraform {
  required_version = ">= 1.9.0" # validations croisées entre variables (max_size >= min_size)

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.0" # data.aws_region expose l'attribut "region" depuis la v6
    }
  }
}
