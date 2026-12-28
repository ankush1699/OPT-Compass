#!/usr/bin/env bash
# Puts new code on the live site without changing its address, and keeps the old server until you say otherwise.
#
#   ./update.sh            start a second server with the code on GitHub, check it, ask, then move the site to it
#                          (stopped or interrupted? run it again: it carries on with the server it already started)
#   ./update.sh --back     after an update: move the site back to the old server
#   ./update.sh --finish   delete the server that is not live (the old one after an update, the new one if you gave up)
#
# The branch is main unless you set GIT_REF=<branch>. CloudFront points at the Elastic IP, so moving that address from one
# server to the other moves the site and the https address stays the same. Until --finish, two servers are billed.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

# Recorded in .state/resources.env, next to what up.sh wrote:
#   INSTANCE_ID        the live server
#   SPARE_INSTANCE_ID  the other one: the new server while it is being checked, the old one after the move
#   UPDATE_PHASE       "checking" before the move, "moved" after it (only then is the spare known to work)
#   CHECK_SG_ID        temporary firewall group that lets this computer reach the new server directly

ANALYTICS_FILE="$HERE/analytics-$(date +%Y%m%d-%H%M%S).json"
SITE_WAIT_TRIES="${SITE_WAIT_TRIES:-120}"   # 10 s apart: 20 minutes for the first boot, which builds the image
MOVE_WAIT_TRIES="${MOVE_WAIT_TRIES:-18}"    # 10 s apart: 3 minutes for the site to answer from the other server
WAIT_S="${WAIT_S:-10}"

WORK="$(mktemp -d)"
NOTE=""
on_exit() {
  local status=$?
  rm -rf "$WORK"
  if [ "$status" != 0 ] && [ -n "$NOTE" ]; then printf '\n%s\n' "$NOTE" >&2; fi
}
trap on_exit EXIT

ask() { # ask QUESTION: true only when the answer is yes
  local answer=""
  read -r -p "$1 Type yes to continue: " answer || true
  [ "$answer" = yes ]
}

server_field() { # server_field ID QUERY
  aws ec2 describe-instances --instance-ids "$1" --query "Reservations[0].Instances[0].$2" --output text
}

address_owner() {
  aws ec2 describe-addresses --allocation-ids "$EIP_ALLOC_ID" --query 'Addresses[0].InstanceId' --output text
}

healthy() { # healthy BASE_URL: the service answers and has its passages
  curl -fsS --max-time 10 "$1/health" 2>/dev/null | grep -Eq '"status":"ok","chunks":[1-9]'
}

remove_check_access() { # take away this computer's direct access to the new server
  [ -n "${CHECK_SG_ID:-}" ] || return 0
  if [ "${UPDATE_PHASE:-}" = checking ] && [ -n "${SPARE_INSTANCE_ID:-}" ]; then
    aws ec2 modify-instance-attribute --instance-id "$SPARE_INSTANCE_ID" --groups "$SG_ID"
  fi
  local i
  for i in 1 2 3 4 5 6; do   # AWS can take a moment to notice that no server uses it any more
    if aws ec2 delete-security-group --group-id "$CHECK_SG_ID" >/dev/null 2>&1; then
      CHECK_SG_ID=""; save CHECK_SG_ID ""
      return 0
    fi
    sleep "$WAIT_S"
  done
  say "note: the unused firewall group $CHECK_SG_ID could not be deleted yet; ./update.sh --finish tries again"
}

add_check_access() { # a temporary firewall group, so this computer can open the new server before it is live
  [ -z "${CHECK_SG_ID:-}" ] || return 0
  CHECK_SG_ID="$(aws ec2 create-security-group --group-name "$PROJECT-check-$(date +%s)" \
    --description "OPT Compass: temporary, lets one computer check a new server" --vpc-id "$VPC" \
    --tag-specifications "ResourceType=security-group,Tags=[$TAGS_EC2]" --query GroupId --output text)"
  save CHECK_SG_ID "$CHECK_SG_ID"
}

record() { # record LIVE SPARE PHASE
  INSTANCE_ID="$1"; SPARE_INSTANCE_ID="$2"; UPDATE_PHASE="$3"
  save INSTANCE_ID "$1"; save SPARE_INSTANCE_ID "$2"; save UPDATE_PHASE "$3"
}

move_site_to() { # move_site_to NEW OLD: true when the Elastic IP is on NEW
  aws ec2 associate-address --allocation-id "$EIP_ALLOC_ID" --instance-id "$1" --allow-reassociation >/dev/null || return 1
  record "$1" "$2" moved
}

site_answers() { # site_answers APP_JS: https works, and (when the file is given) serves the same page as that server
  local i
  for i in $(seq 1 "$MOVE_WAIT_TRIES"); do
    if healthy "https://$CLOUDFRONT_DOMAIN" &&
      curl -fsS --max-time 20 "https://$CLOUDFRONT_DOMAIN/static/app.js" -o "$WORK/site.js" 2>/dev/null &&
      { [ -z "$1" ] || cmp -s "$1" "$WORK/site.js"; }; then
      return 0
    fi
    sleep "$WAIT_S"
  done
  return 1
}

MODE="${1:-}"
case "$MODE" in ""|--back|--finish) ;; *) die "unknown option $MODE; see the top of this file" ;; esac

require_login
load
for name in INSTANCE_ID EIP_ALLOC_ID SG_ID CLOUDFRONT_DOMAIN; do
  [ -n "${!name:-}" ] || die "$name is not in $STATE_FILE; run this on the computer and in the folder that ran ./up.sh"
done

# AWS knows which server is live; an interrupted run may not have written it down.
LIVE="$(address_owner)"
if [ "$LIVE" = "${SPARE_INSTANCE_ID:-}" ]; then
  record "$SPARE_INSTANCE_ID" "$INSTANCE_ID" moved
elif [ "$LIVE" != "$INSTANCE_ID" ]; then
  die "the site's address is on server '$LIVE', which this folder does not know; nothing was changed"
fi

if [ "$MODE" = --back ]; then
  [ -n "${SPARE_INSTANCE_ID:-}" ] && [ "${UPDATE_PHASE:-}" = moved ] || die "there is no earlier server to go back to"
  [ "$(server_field "$SPARE_INSTANCE_ID" State.Name)" = running ] || die "server $SPARE_INSTANCE_ID is not running"
  say "moving the site from $INSTANCE_ID back to $SPARE_INSTANCE_ID..."
  move_site_to "$SPARE_INSTANCE_ID" "$INSTANCE_ID" || die "AWS refused to move the address; the site is still on $INSTANCE_ID"
  site_answers "" || die "the address moved, but https://$CLOUDFRONT_DOMAIN/health does not answer yet; try it in a minute, or ./update.sh --back again"
  say "The site is back on $INSTANCE_ID. ./update.sh --finish deletes the other server."
  exit 0
fi

if [ "$MODE" = --finish ]; then
  [ -n "${SPARE_INSTANCE_ID:-}" ] || die "there is no second server to delete"
  healthy "https://$CLOUDFRONT_DOMAIN" || die "the live site does not answer, so the second server was kept"
  say "live:   $INSTANCE_ID  https://$CLOUDFRONT_DOMAIN/"
  say "delete: $SPARE_INSTANCE_ID, with its disk (database and visitor counts)"
  ask "" || die "stopped, nothing was deleted"
  aws ec2 terminate-instances --instance-ids "$SPARE_INSTANCE_ID" >/dev/null
  aws ec2 wait instance-terminated --instance-ids "$SPARE_INSTANCE_ID"
  record "$INSTANCE_ID" "" ""
  remove_check_access
  say "Deleted. One server is left: $INSTANCE_ID."
  exit 0
fi

[ "${UPDATE_PHASE:-}" != moved ] || [ -z "${SPARE_INSTANCE_ID:-}" ] ||
  die "the last update still has its other server ($SPARE_INSTANCE_ID); run ./update.sh --finish (or --back) first"
MY_IP="$(curl -4 -fsS --max-time 10 https://checkip.amazonaws.com | tr -d '[:space:]')" || die "could not look up this computer's IP address"
printf '%s' "$MY_IP" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' || die "unexpected IP address '$MY_IP'"

VPC="$(server_field "$INSTANCE_ID" VpcId)"
# Ask before anything is created: this permission is needed at the end, and older copies of iam-policy.json lack it.
allowed="$(aws ec2 modify-instance-attribute --dry-run --instance-id "$INSTANCE_ID" --groups "$SG_ID" 2>&1 || true)"
case "$allowed" in
  *DryRunOperation*) ;;
  *) die "this AWS user may not change a server's security groups (ec2:ModifyInstanceAttribute, see iam-policy.json): $allowed" ;;
esac

if [ -z "${SPARE_INSTANCE_ID:-}" ]; then
  [ -f "$SECRETS_FILE" ] || die "$SECRETS_FILE is missing; it holds the API key and stats key the new server should keep"
  API_KEY="$(sed -n 's/^API_KEY=//p' "$SECRETS_FILE")"; STATS_KEY="$(sed -n 's/^STATS_KEY=//p' "$SECRETS_FILE")"
  [ -n "$API_KEY" ] && [ -n "$STATS_KEY" ] || die "$SECRETS_FILE does not hold both API_KEY and STATS_KEY"
  read_settings
  find_image
  COMMIT="$(git ls-remote "$REPO_URL" "refs/heads/$GIT_REF" | cut -c1-7)"
  SUBNET="$(server_field "$INSTANCE_ID" SubnetId)"
  say "account $ACCOUNT, region $REGION"
  say "live now: $INSTANCE_ID  https://$CLOUDFRONT_DOMAIN/"
  say "This will start a second $INSTANCE_TYPE server with branch $GIT_REF (commit $COMMIT). The live site is not touched"
  say "until the new server has passed its checks and you say yes again. Two servers are billed until ./update.sh --finish."
  ask "" || die "stopped, nothing was changed"

  NOTE="Stopped. The live site was not changed. Run ./update.sh to try again."
  add_check_access
  SALT="$(openssl rand -hex 16)"; DB_PASSWORD="$(openssl rand -hex 16)"
  write_user_data "$WORK/user-data"
  say "starting the new server..."
  NEW="$(launch_server "$WORK/user-data" "$SUBNET" "$SG_ID" "$CHECK_SG_ID")"
  record "$INSTANCE_ID" "$NEW" checking
else
  [ "${UPDATE_PHASE:-}" = checking ] || die "server $SPARE_INSTANCE_ID failed after an earlier move; run ./update.sh --finish to delete it first"
  say "carrying on with the server started earlier: $SPARE_INSTANCE_ID"
fi
NOTE="Stopped. The live site was not changed. ./update.sh carries on with the new server; ./update.sh --finish deletes it."

# Direct access for this computer only (its address may have changed since an earlier run).
add_check_access
aws ec2 wait instance-running --instance-ids "$SPARE_INSTANCE_ID"
aws ec2 modify-instance-attribute --instance-id "$SPARE_INSTANCE_ID" --groups "$SG_ID" "$CHECK_SG_ID"
if ! refused="$(aws ec2 authorize-security-group-ingress --group-id "$CHECK_SG_ID" --protocol tcp --port 80 --cidr "$MY_IP/32" 2>&1)"; then
  case "$refused" in *InvalidPermission.Duplicate*) ;; *) die "could not open the new server to this computer: $refused" ;; esac
fi
NEW_IP="$(server_field "$SPARE_INSTANCE_ID" PublicIpAddress)"
[ "$NEW_IP" != None ] || die "the new server has no public address"
DIRECT="http://$NEW_IP"

say "waiting for $SPARE_INSTANCE_ID ($NEW_IP); it builds the image on first boot, about 10 minutes..."
ready=0
for i in $(seq 1 "$SITE_WAIT_TRIES"); do
  if healthy "$DIRECT"; then ready=1; break; fi
  [ $((i % 6)) = 0 ] && say "  still waiting ($((i / 6)) min)..."
  sleep "$WAIT_S"
done
[ "$ready" = 1 ] || die "the new server did not answer in time"

curl -fsS --max-time 20 "$DIRECT/" -o "$WORK/index.html" || die "the new server is healthy but does not serve the page"
curl -fsS --max-time 20 "$DIRECT/static/app.js" -o "$WORK/new.js" || die "the new server does not serve the page's script"
say ""
say "health:    $(curl -fsS --max-time 10 "$DIRECT/health")"
say "page:      $DIRECT/  (only this computer can open it)"
# One real question, to see that the Gemini key works there.
if curl -fsS --max-time 120 -N "$DIRECT/demo/ask" -H 'content-type: application/json' \
  -d '{"question":"How many days of unemployment are allowed on post-completion OPT?"}' 2>/dev/null | grep '^event: done' >/dev/null; then
  say "question:  answered"
else
  say "question:  NOT answered (Gemini may be busy or out of quota; try one on the page above)"
fi
# The visitor counts are in the old server's database and do not move. Keep a copy of the daily totals.
STATS_KEY="$(sed -n 's/^STATS_KEY=//p' "$SECRETS_FILE")"
if ( umask 077; printf 'header = "X-Stats-Key: %s"\n' "$STATS_KEY" |
  curl -fsS --max-time 20 -K - "https://$CLOUDFRONT_DOMAIN/stats?days=365" -o "$ANALYTICS_FILE" 2>/dev/null ); then
  say "analytics: daily totals saved to $ANALYTICS_FILE; the new server starts from zero"
else
  rm -f "$ANALYTICS_FILE"
  say "analytics: could NOT be saved; the counts stay on the old server and are lost when it is deleted"
fi
say ""
ask "Move https://$CLOUDFRONT_DOMAIN/ to the new server?" || die "not moved"

remove_check_access
OLD="$INSTANCE_ID"
move_site_to "$SPARE_INSTANCE_ID" "$OLD" || die "AWS refused to move the address"
NOTE=""
say "moved; checking the site..."
if ! site_answers "$WORK/new.js"; then
  say "the site does not answer from the new server; moving it back..."
  BAD="$INSTANCE_ID"
  move_site_to "$OLD" "$BAD" || die "could not move the site back; run ./update.sh --back"
  # The new server failed behind CloudFront, so it is not something --back should offer.
  record "$OLD" "$BAD" failed
  die "the update was undone and the site is on the old server; ./update.sh --finish deletes the new one"
fi
say ""
say "Live from the new server: https://$CLOUDFRONT_DOMAIN/"
say "The old server ($SPARE_INSTANCE_ID) is still running and billed. Look at the site, then:"
say "  ./update.sh --finish   delete the old server"
say "  ./update.sh --back     return to the old server"
