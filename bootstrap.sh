#!/bin/bash
# Amorçage NovaSphere : installe nginx, lit le secret de SON environnement, publie la page.
# Ce fichier est un modèle templatefile : les variables Terraform sont entre $${...},
# les variables bash sont écrites $VAR sans accolades pour ne pas être interprétées.
# Ne JAMAIS activer "set -x" : la sortie de user-data est copiée dans /var/log/cloud-init-output.log.
set -euo pipefail
umask 077

ENVIRONMENT="${environment}"
PARAM_NAME="${secret_parameter_name}"
REGION="${region}"
PAGE_MESSAGE="${page_message}"
APP_PORT="${app_port}"

# 1. Installation du service
dnf install -y nginx
sed -i "s/listen       80;/listen       $APP_PORT;/; s/listen       \[::\]:80;/listen       [::]:$APP_PORT;/" /etc/nginx/nginx.conf

# 2. Lecture du secret via le profil IAM de l'instance (aucun identifiant dans ce script)
install -d -m 700 /etc/novasphere
if aws ssm get-parameter --region "$REGION" --name "$PARAM_NAME" --with-decryption \
  --query Parameter.Value --output text >/etc/novasphere/app_secret 2>/dev/null; then
  SECRET_STATUS="oui"
  FINGERPRINT=$(sha256sum /etc/novasphere/app_secret | cut -c1-8)
else
  rm -f /etc/novasphere/app_secret
  SECRET_STATUS="non"
  FINGERPRINT="-"
fi

# 3. Identité de l'instance via IMDSv2 (jeton obligatoire)
TOKEN=$(curl -sS -X PUT "http://169.254.169.254/latest/api/token" -H "X-aws-ec2-metadata-token-ttl-seconds: 60")
INSTANCE_ID=$(curl -sS -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/instance-id)
AZ=$(curl -sS -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/placement/availability-zone)

# 4. Page servie sur / : environnement identifiable, preuve de lecture du secret SANS sa valeur
umask 022
cat >/usr/share/nginx/html/index.html <<EOF
<!doctype html>
<html lang="fr">
<head><meta charset="utf-8"><title>NovaSphere $ENVIRONMENT</title></head>
<body style="font-family:sans-serif;max-width:40rem;margin:3rem auto">
  <h1>NovaSphere &mdash; environnement : $ENVIRONMENT</h1>
  <p>$PAGE_MESSAGE</p>
  <ul>
    <li>Secret chargé : <strong>$SECRET_STATUS</strong> (empreinte sha256 tronquée : $FINGERPRINT)</li>
    <li>Instance : $INSTANCE_ID ($AZ)</li>
  </ul>
</body>
</html>
EOF

# 5. Démarrage du service
systemctl enable --now nginx
