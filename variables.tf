variable "project" {
  description = "Nom court du projet, utilisé comme préfixe des ressources."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,15}$", var.project))
    error_message = "project : minuscules, chiffres et tirets, 2 à 16 caractères (les noms d'ALB et de target group sont limités à 32)."
  }
}

variable "environment" {
  description = "Nom de l'environnement (dev ou prod). Affiché sur la page et utilisé dans le chemin du secret."
  type        = string

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment doit valoir \"dev\" ou \"prod\"."
  }
}

variable "vpc_id" {
  description = "ID du VPC (fourni par le module vpc du registre, côté appelant)."
  type        = string
}

variable "subnet_ids" {
  description = "Subnets publics dans lesquels placer l'ALB et les instances (au moins deux zones)."
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) >= 2
    error_message = "Il faut au moins deux subnets (deux zones de disponibilité) : un ALB l'exige."
  }
}

variable "ami_id" {
  description = "AMI des instances (Amazon Linux 2023 conseillée : AWS CLI et dnf présents)."
  type        = string
}

variable "instance_type" {
  description = "Type d'instance EC2."
  type        = string
  default     = "t3.micro"

  validation {
    condition     = can(regex("^t[23]a?\\.(nano|micro|small|medium)$", var.instance_type))
    error_message = "Seules les familles t2/t3/t3a de nano à medium sont acceptées (budget et restrictions du Learner Lab)."
  }
}

variable "instance_profile_name" {
  description = "Profil d'instance IAM qui permet de lire le secret dans Parameter Store (LabInstanceProfile dans le Learner Lab)."
  type        = string
}

variable "secret_parameter_name" {
  description = "Chemin du paramètre SecureString que l'instance lit au démarrage. Ce n'est que le NOM, jamais la valeur."
  type        = string

  validation {
    condition     = startswith(var.secret_parameter_name, "/")
    error_message = "secret_parameter_name doit être un chemin absolu Parameter Store, ex. /novasphere/dev/app_secret."
  }
}

variable "app_port" {
  description = "Port sur lequel le service écoute sur les instances."
  type        = number
  default     = 80
}

variable "page_message" {
  description = "Message libre affiché sur la page (pratique pour une pull request de démonstration avec un changement visible)."
  type        = string
  default     = "Bienvenue sur NovaSphere"

  validation {
    condition     = can(regex("^[^\"'`$\\\\<>]{1,120}$", var.page_message))
    error_message = "page_message : 1 à 120 caractères, sans guillemets, $, \\, backtick ni chevrons (il est injecté dans un script bash et une page HTML)."
  }
}

variable "min_size" {
  description = "Nombre minimal d'instances dans l'ASG."
  type        = number
  default     = 2

  validation {
    condition     = var.min_size >= 2
    error_message = "min_size doit être au moins 2 (exigence du socle : haute disponibilité sur deux zones)."
  }
}

variable "max_size" {
  description = "Nombre maximal d'instances dans l'ASG."
  type        = number
  default     = 3

  validation {
    condition     = var.max_size >= var.min_size
    error_message = "max_size doit être supérieur ou égal à min_size."
  }
}

variable "desired_capacity" {
  description = "Nombre d'instances souhaité. null = min_size."
  type        = number
  default     = null
}

variable "tags" {
  description = "Tags supplémentaires appliqués aux ressources du module."
  type        = map(string)
  default     = {}
}
