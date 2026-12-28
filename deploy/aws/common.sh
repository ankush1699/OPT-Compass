#!/usr/bin/env bash
# Shared settings and helpers for up.sh, update.sh, status.sh and down.sh. Sourced, not run.
# Runs on a Mac too, so nothing here or in those scripts may need a bash newer than 3.2.
set -euo pipefail

export AWS_PAGER=""
REGION="${AWS_REGION:-us-east-1}"
export AWS_DEFAULT_REGION="$REGION"

PROJECT=opt-compass
INSTANCE_TYPE="${INSTANCE_TYPE:-t4g.small}"   # 2 GB RAM, ARM; the service measured about 1.3 GB with both models loaded
DISK_GB="${DISK_GB:-20}"
GIT_REF="${GIT_REF:-main}"                     # the branch the server clones; it must be pushed to GitHub
REPO_URL=https://github.com/ankush1699/opt-compass.git

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$HERE/../.." && pwd)"
STATE_DIR="$HERE/.state"                       # gitignored: resource ids and the generated keys
STATE_FILE="$STATE_DIR/resources.env"
SECRETS_FILE="$STATE_DIR/secrets.env"
TAGS_EC2="{Key=Project,Value=$PROJECT}"

say() { printf '%s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

# save KEY VALUE: write a created resource's id down at once, so down.sh can remove it even if up.sh stops half-way.
save() {
  mkdir -p "$STATE_DIR"
  chmod 700 "$STATE_DIR"
  touch "$STATE_FILE"
  { grep -v "^$1=" "$STATE_FILE" || true; printf '%s=%s\n' "$1" "$2"; } > "$STATE_FILE.tmp"
  mv "$STATE_FILE.tmp" "$STATE_FILE"
}

load() {
  if [ -f "$STATE_FILE" ]; then
    # shellcheck disable=SC1090
    . "$STATE_FILE"
  fi
}

confirm() {
  local answer
  read -r -p "$1 Type yes to continue: " answer
  [ "$answer" = yes ] || die "stopped, nothing was changed"
}

require_login() {
  ACCOUNT="$(aws sts get-caller-identity --query Account --output text 2>/dev/null)" ||
    die "no working AWS login; run: aws configure"
}

env_value() { # value of KEY in the repo-root .env, without surrounding quotes
  { grep -E "^$1=" "$REPO_ROOT/.env" 2>/dev/null || true; } | tail -1 | cut -d= -f2- | sed -E "s/^[\"']//; s/[\"']$//"
}

# read_settings: the model settings from .env, and a check that the server will be able to clone the branch.
read_settings() {
  LLM_PROVIDER_VALUE="$(env_value LLM_PROVIDER)"; LLM_PROVIDER_VALUE="${LLM_PROVIDER_VALUE:-gemini}"
  LLM_MODEL_VALUE="$(env_value LLM_MODEL)"
  GEMINI_KEY_VALUE="$(env_value GEMINI_API_KEY)"
  [ "$LLM_PROVIDER_VALUE" = gemini ] || die "this deployment is set up for the Gemini free tier; LLM_PROVIDER in .env is '$LLM_PROVIDER_VALUE'"
  [ -n "$LLM_MODEL_VALUE" ] || die "LLM_MODEL is empty in the repo-root .env"
  [ -n "$GEMINI_KEY_VALUE" ] || die "GEMINI_API_KEY is empty in the repo-root .env"
  git ls-remote --exit-code "$REPO_URL" "refs/heads/$GIT_REF" >/dev/null ||
    die "branch '$GIT_REF' is not on GitHub; push it (or set GIT_REF=<branch>) because the server clones it"
  curl -fsI "https://raw.githubusercontent.com/ankush1699/opt-compass/$GIT_REF/docker-compose.yml" >/dev/null 2>&1 ||
    die "branch '$GIT_REF' on GitHub has no docker-compose.yml (merge the Docker work into it, or set GIT_REF=<branch>)"
}

find_image() {
  AMI="$(aws ec2 describe-images --owners 099720109477 \
    --filters 'Name=name,Values=ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-arm64-server-*' 'Name=state,Values=available' \
    --query 'sort_by(Images,&CreationDate)[-1].ImageId' --output text)"
}

# write_user_data FILE: the first-boot script. Needs read_settings, and API_KEY, STATS_KEY, SALT and DB_PASSWORD.
# No "set -x" here: the console output would then show the commands, and the .env is written from a variable.
write_user_data() {
  local env_b64
  env_b64="$(printf '%s\n' \
    "LLM_PROVIDER=gemini" "LLM_MODEL=$LLM_MODEL_VALUE" "GEMINI_API_KEY=$GEMINI_KEY_VALUE" "GEMINI_FREE_TIER=1" \
    "DEMO_ENABLED=1" "TRUST_PROXY_HEADERS=1" "API_BIND=0.0.0.0" "API_PORT=80" \
    "API_KEYS=owner:$API_KEY" "STATS_KEY=$STATS_KEY" "ANALYTICS_SALT=$SALT" "POSTGRES_PASSWORD=$DB_PASSWORD" | base64 | tr -d '\n')"
  cat > "$1" <<SCRIPT
#!/bin/bash
set -eu
exec >> /var/log/opt-compass-init.log 2>&1
export DEBIAN_FRONTEND=noninteractive
echo "start \$(date -u)"
apt-get update -y
apt-get install -y docker.io docker-compose-v2 git
systemctl enable --now docker
fallocate -l 2G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile
echo '/swapfile none swap sw 0 0' >> /etc/fstab
git clone --depth 1 --branch "$GIT_REF" "$REPO_URL" /opt/opt-compass
cd /opt/opt-compass
echo '$env_b64' | base64 -d > .env
chmod 600 .env
docker compose up -d --build
echo "done \$(date -u)"
SCRIPT
}

# launch_server USER_DATA_FILE SUBNET SECURITY_GROUP...: starts one server and prints its id. Needs find_image.
launch_server() {
  local user_data="$1" subnet="$2"
  shift 2
  aws ec2 run-instances --image-id "$AMI" --instance-type "$INSTANCE_TYPE" --subnet-id "$subnet" --security-group-ids "$@" \
    --block-device-mappings "DeviceName=/dev/sda1,Ebs={VolumeSize=$DISK_GB,VolumeType=gp3,DeleteOnTermination=true}" \
    --metadata-options HttpTokens=required,HttpPutResponseHopLimit=1,HttpEndpoint=enabled \
    --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=$PROJECT},$TAGS_EC2]" "ResourceType=volume,Tags=[$TAGS_EC2]" \
    --user-data "file://$user_data" --query 'Instances[0].InstanceId' --output text
}
