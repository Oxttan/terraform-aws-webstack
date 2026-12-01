# terraform-aws-webstack

Module Terraform de l'équipe NovaSphere : la « pile web » commune à `dev` et `prod`.

Il crée : Security Group de l'ALB, Security Group des instances (trafic uniquement depuis l'ALB, aucun SSH),
Launch Template (IMDSv2 exigé, profil IAM, disque chiffré, script d'amorçage), Application Load Balancer,
target group, listener HTTP 80, Auto Scaling Group (min 2, `health_check_type = "ELB"`, instance refresh).

Le VPC n'est **pas** créé ici : il vient du module public `terraform-aws-modules/vpc/aws`, appelé par le projet.
Le module ne contient aucun bloc `provider` : c'est l'appelant qui le configure.

## Utilisation

```hcl
module "webstack" {
  source = "git::https://github.com/Oxttan/terraform-aws-webstack.git?ref=v1.0.0"

  project               = "novasphere"
  environment           = "dev"
  vpc_id                = module.vpc.vpc_id
  subnet_ids            = module.vpc.public_subnets
  ami_id                = data.aws_ami.al2023.id
  instance_profile_name = "LabInstanceProfile"
  secret_parameter_name = aws_ssm_parameter.app_secret.name
}
```

## Entrées

| Nom | Type | Défaut | Validation |
|---|---|---|---|
| `project` | string | — | `^[a-z][a-z0-9-]{1,15}$` |
| `environment` | string | — | `dev` ou `prod` |
| `vpc_id` | string | — | |
| `subnet_ids` | list(string) | — | au moins 2 |
| `ami_id` | string | — | |
| `instance_type` | string | `t3.micro` | t2/t3/t3a nano à medium |
| `instance_profile_name` | string | — | |
| `secret_parameter_name` | string | — | commence par `/` |
| `app_port` | number | `80` | |
| `page_message` | string | `Bienvenue sur NovaSphere` | sans caractères spéciaux shell/HTML |
| `min_size` | number | `2` | ≥ 2 |
| `max_size` | number | `3` | ≥ `min_size` |
| `desired_capacity` | number | `null` (= `min_size`) | |
| `tags` | map(string) | `{}` | |

## Sorties

`alb_dns_name`, `target_group_arn`, `asg_name`, `alb_security_group_id`, `web_security_group_id`.

## Tests

```bash
terraform init -backend=false
terraform test
```

Les tests (`tests/webstack.tftest.hcl`) utilisent `mock_provider` : aucun identifiant AWS, rien n'est créé.
Ils vérifient IMDSv2, l'ASG, la fermeture du SG des instances, le chemin du secret par environnement,
et le refus des entrées invalides. Ils tournent dans la CI (`.github/workflows/ci.yml`).

## Versions

Une version par évolution, publiée par un tag `vX.Y.Z`, **jamais déplacée ni modifiée** après publication.

| Tag | Contenu |
|---|---|
| v1.0.0 | Première version : SG, Launch Template, ALB, target group, listener, ASG, tests |
| v1.1.0 | Correctif : descriptions de SG sans accents ni apostrophes (refusées par l'API EC2) + test associé |
