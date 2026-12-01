#!/bin/bash
# Serves Grabbit downloads from our own hostname instead of the bare
# *.cloudfront.net one. Browsers (Chrome's Safe Browsing in particular) trust
# downloads more from a domain with a history than from a random CDN hostname.
#
#   scripts/domain.sh            # show what would change
#   scripts/domain.sh --apply    # do it (safe to re-run; picks up where it left off)
#
# Needs: make infra-apply done, DOWNLOAD_DOMAIN in release.local.env, and the
# domain's DNS in Route 53 in the same AWS account.
#
# Steps: ACM certificate (us-east-1, DNS-validated) → CloudFront alias →
# Route 53 A/AAAA alias records → existing release files rewritten to use the
# new address. The cloudfront.net hostname keeps working, so copies already
# installed (whose update feed URL points at it) still find updates.
set -euo pipefail
cd "$(dirname "$0")/.."

ENV_FILE=release.local.env
[ -f "$ENV_FILE" ] || { echo "Missing $ENV_FILE."; exit 1; }
source "$ENV_FILE"
: "${AWS_PROFILE:?}" "${BUCKET:?Run make infra-apply first}" "${PREFIX:?}"
: "${CF_DISTRIBUTION_ID:?Run make infra-apply first}" "${CF_DOMAIN:?}"
: "${DOWNLOAD_DOMAIN:?Set DOWNLOAD_DOMAIN in $ENV_FILE (e.g. grabbit.example.com)}"
: "${AWS_REGION:=eu-west-1}"
export AWS_PROFILE AWS_REGION
DOMAIN=$DOWNLOAD_DOMAIN
CF_ZONE=Z2FDTNDATAQYW2   # the fixed Route 53 hosted zone ID for every CloudFront alias
TMP=dist/domain          # working files (git-ignored; make clean removes them)

APPLY=0; [ "${1:-}" = "--apply" ] && APPLY=1
step() { printf '\n\033[1m▸ %s\033[0m\n' "$*"; }
die()  { printf '\033[31m✗ %s\033[0m\n' "$*"; exit 1; }

aws sts get-caller-identity >/dev/null 2>&1 || die "Not signed in to AWS. Run: aws sso login --profile $AWS_PROFILE"

# Hosted zone: the longest public zone that DOMAIN sits in.
ZONE_ID=""; name=$DOMAIN
while [[ "$name" == *.* ]]; do
    ZONE_ID=$(aws route53 list-hosted-zones-by-name --dns-name "$name." --max-items 1 \
        --query "HostedZones[?Name=='$name.' && Config.PrivateZone==\`false\`].Id | [0]" --output text)
    [ "$ZONE_ID" != "None" ] && [ -n "$ZONE_ID" ] && break
    ZONE_ID=""; name=${name#*.}
done
[ -n "$ZONE_ID" ] || die "No public Route 53 hosted zone found for $DOMAIN in this account."
ZONE_ID=${ZONE_ID#/hostedzone/}

CERT_ARN=$(aws acm list-certificates --region us-east-1 \
    --certificate-statuses ISSUED PENDING_VALIDATION \
    --query "CertificateSummaryList[?DomainName=='$DOMAIN'].CertificateArn | [0]" --output text)
[ "$CERT_ARN" = "None" ] && CERT_ARN=""
ALIASES=$(aws cloudfront get-distribution-config --id "$CF_DISTRIBUTION_ID" \
    --query 'DistributionConfig.Aliases.Items' --output text)

cat <<PLAN
Domain:        $DOMAIN  (Route 53 zone $name, $ZONE_ID)
Distribution:  $CF_DISTRIBUTION_ID ($CF_DOMAIN)
  • ACM certificate (us-east-1)   ${CERT_ARN:+exists: }${CERT_ARN:-request, validated by a DNS record in $name}
  • CloudFront alternate name     $([[ " $ALIASES " == *" $DOMAIN "* ]] && echo "already set" || echo "add $DOMAIN with that certificate")
  • Route 53                      A/AAAA alias $DOMAIN → $CF_DOMAIN
  • Release files                 rewrite index.html, releases.json, latest.json to https://$DOMAIN/
PLAN
[ "$APPLY" = 1 ] || { echo; echo "Nothing changed. Run with --apply to do this."; exit 0; }
mkdir -p "$TMP"

upsert() {  # upsert <change-batch JSON>
    local id; id=$(aws route53 change-resource-record-sets --hosted-zone-id "$ZONE_ID" \
        --change-batch "$1" --query ChangeInfo.Id --output text)
    aws route53 wait resource-record-sets-changed --id "$id"
}

# ── Certificate ──────────────────────────────────────────────────────────────
if [ -z "$CERT_ARN" ]; then
    step "Requesting certificate for $DOMAIN"
    CERT_ARN=$(aws acm request-certificate --region us-east-1 --domain-name "$DOMAIN" \
        --validation-method DNS --idempotency-token "grabbit$(date +%s)" \
        --tags Key=app,Value=grabbit --query CertificateArn --output text)
fi
STATUS=$(aws acm describe-certificate --region us-east-1 --certificate-arn "$CERT_ARN" \
    --query Certificate.Status --output text)
if [ "$STATUS" != ISSUED ]; then
    step "Adding the validation record"
    for _ in $(seq 30); do   # ACM takes a few seconds to produce the record
        read -r RR_NAME RR_VALUE < <(aws acm describe-certificate --region us-east-1 \
            --certificate-arn "$CERT_ARN" --output text \
            --query 'Certificate.DomainValidationOptions[0].ResourceRecord.[Name,Value]')
        [ "$RR_NAME" != None ] && [ -n "$RR_NAME" ] && break
        sleep 2
    done
    [ "$RR_NAME" != None ] || die "ACM didn't produce a validation record."
    upsert "{\"Changes\":[{\"Action\":\"UPSERT\",\"ResourceRecordSet\":{\"Name\":\"$RR_NAME\",
        \"Type\":\"CNAME\",\"TTL\":300,\"ResourceRecords\":[{\"Value\":\"$RR_VALUE\"}]}}]}"
    step "Waiting for the certificate to be issued (usually a few minutes)"
    aws acm wait certificate-validated --region us-east-1 --certificate-arn "$CERT_ARN"
fi
echo "Certificate: $CERT_ARN"

# ── CloudFront alias ─────────────────────────────────────────────────────────
if [[ " $ALIASES " != *" $DOMAIN "* ]]; then
    step "Adding $DOMAIN to the distribution"
    aws cloudfront get-distribution-config --id "$CF_DISTRIBUTION_ID" > "$TMP/dist.json"
    ETAG=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["ETag"])' "$TMP/dist.json")
    python3 - "$TMP/dist.json" "$DOMAIN" "$CERT_ARN" > "$TMP/config.json" <<'PY'
import json, sys
cfg = json.load(open(sys.argv[1]))["DistributionConfig"]
items = [a for a in cfg.get("Aliases", {}).get("Items", []) if a != sys.argv[2]] + [sys.argv[2]]
cfg["Aliases"] = {"Quantity": len(items), "Items": items}
cfg["ViewerCertificate"] = {"ACMCertificateArn": sys.argv[3], "SSLSupportMethod": "sni-only",
                            "MinimumProtocolVersion": "TLSv1.2_2021"}
print(json.dumps(cfg))
PY
    aws cloudfront update-distribution --id "$CF_DISTRIBUTION_ID" --if-match "$ETAG" \
        --distribution-config "file://$TMP/config.json" >/dev/null
fi

# ── DNS ──────────────────────────────────────────────────────────────────────
step "Pointing $DOMAIN at the distribution"
IPV6=$(aws cloudfront get-distribution-config --id "$CF_DISTRIBUTION_ID" \
    --query DistributionConfig.IsIPV6Enabled --output text)
TYPES="A"; [ "$IPV6" = True ] && TYPES="A AAAA"
CHANGES=""
for t in $TYPES; do
    CHANGES+="${CHANGES:+,}{\"Action\":\"UPSERT\",\"ResourceRecordSet\":{\"Name\":\"$DOMAIN\",\"Type\":\"$t\",
        \"AliasTarget\":{\"HostedZoneId\":\"$CF_ZONE\",\"DNSName\":\"$CF_DOMAIN\",\"EvaluateTargetHealth\":false}}}"
done
upsert "{\"Changes\":[$CHANGES]}"

step "Waiting for CloudFront to deploy the change (can take 5–10 minutes)"
aws cloudfront wait distribution-deployed --id "$CF_DISTRIBUTION_ID"

# ── Save, then move the published release files to the new address ───────────
grep -v '^DOWNLOAD_DOMAIN=' "$ENV_FILE" > "$ENV_FILE.tmp" || true
mv "$ENV_FILE.tmp" "$ENV_FILE"; echo "DOWNLOAD_DOMAIN=$DOMAIN" >> "$ENV_FILE"

step "Rewriting published release files to https://$DOMAIN/"
for f in index.html releases.json latest.json; do
    aws s3 cp "s3://$BUCKET/$PREFIX/$f" "$TMP/$f" --only-show-errors 2>/dev/null || continue
    sed -i '' "s#https://$CF_DOMAIN/#https://$DOMAIN/#g" "$TMP/$f"
    case $f in *.html) type="text/html; charset=utf-8" ;; *) type=application/json ;; esac
    aws s3 cp "$TMP/$f" "s3://$BUCKET/$PREFIX/$f" --only-show-errors \
        --cache-control "public, max-age=60" --content-type "$type"
done

echo
echo "Done. Download page:"
echo "  https://$DOMAIN/$PREFIX/index.html"
