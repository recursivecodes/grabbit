#!/bin/bash
# One-time AWS setup for Grabbit releases: a private S3 bucket served through
# its own CloudFront distribution (origin access control, HTTPS only).
#
#   scripts/infra.sh            # show what would be created
#   scripts/infra.sh --apply    # create it, and save the details to release.local.env
#
# Uses AWS_PROFILE / AWS_REGION from release.local.env (or the environment).
set -euo pipefail
cd "$(dirname "$0")/.."

ENV_FILE=release.local.env
[ -f "$ENV_FILE" ] && source "$ENV_FILE"
: "${AWS_PROFILE:?Set AWS_PROFILE in $ENV_FILE}"
: "${AWS_REGION:=eu-west-1}"
export AWS_PROFILE AWS_REGION

if [ -n "${CF_DISTRIBUTION_ID:-}" ]; then
    echo "Already set up: bucket $BUCKET, distribution $CF_DISTRIBUTION_ID."
    echo "Download page: https://$CF_DOMAIN/$PREFIX/index.html"
    exit 0
fi

APPLY=0; [ "${1:-}" = "--apply" ] && APPLY=1

ACCOUNT=$(aws sts get-caller-identity --query Account --output text 2>/dev/null) || {
    echo "Not signed in to AWS. Run: aws sso login --profile $AWS_PROFILE"; exit 1; }

BUCKET=${BUCKET:-grabbit-releases-$(openssl rand -hex 4)}
PREFIX=${PREFIX:-$(openssl rand -hex 12)}     # the unguessable path

cat <<PLAN
Account:   $ACCOUNT (profile $AWS_PROFILE, region $AWS_REGION)
Creates:
  • S3 bucket       $BUCKET  (private: public access blocked, SSE-S3 encryption)
  • CloudFront OAC  grabbit-releases-oac-$BUCKET  (CloudFront signs its requests to S3)
  • CloudFront      distribution in front of the bucket (HTTPS, PriceClass_100, cache honours Cache-Control)
  • Bucket policy   allowing only that distribution to read objects
Release files will live under:  /$PREFIX/
PLAN

if [ "$APPLY" != 1 ]; then
    echo; echo "Nothing created. Run with --apply to create these."; exit 0
fi

echo; echo "Creating bucket…"
aws s3api create-bucket --bucket "$BUCKET" \
    --create-bucket-configuration LocationConstraint="$AWS_REGION" >/dev/null
aws s3api put-public-access-block --bucket "$BUCKET" --public-access-block-configuration \
    BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
aws s3api put-bucket-encryption --bucket "$BUCKET" --server-side-encryption-configuration \
    '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
aws s3api put-bucket-tagging --bucket "$BUCKET" --tagging 'TagSet=[{Key=app,Value=grabbit}]'

echo "Creating origin access control…"
OAC_ID=$(aws cloudfront create-origin-access-control --origin-access-control-config \
    "Name=grabbit-releases-oac-$BUCKET,SigningProtocol=sigv4,SigningBehavior=always,OriginAccessControlOriginType=s3" \
    --query OriginAccessControl.Id --output text)

echo "Creating CloudFront distribution…"
ORIGIN="$BUCKET.s3.$AWS_REGION.amazonaws.com"
CONFIG=$(cat <<JSON
{
  "CallerReference": "grabbit-$(date +%s)",
  "Comment": "Grabbit releases",
  "Enabled": true,
  "PriceClass": "PriceClass_100",
  "HttpVersion": "http2and3",
  "Origins": {"Quantity": 1, "Items": [{
    "Id": "s3-$BUCKET",
    "DomainName": "$ORIGIN",
    "OriginAccessControlId": "$OAC_ID",
    "S3OriginConfig": {"OriginAccessIdentity": ""}
  }]},
  "DefaultCacheBehavior": {
    "TargetOriginId": "s3-$BUCKET",
    "ViewerProtocolPolicy": "redirect-to-https",
    "CachePolicyId": "658327ea-f89d-4fab-a63d-7e88639e58f6",
    "Compress": true,
    "AllowedMethods": {"Quantity": 2, "Items": ["GET", "HEAD"],
                       "CachedMethods": {"Quantity": 2, "Items": ["GET", "HEAD"]}}
  }
}
JSON
)
read -r CF_ID CF_ARN CF_DOMAIN < <(aws cloudfront create-distribution --distribution-config "$CONFIG" \
    --query 'Distribution.[Id,ARN,DomainName]' --output text)

echo "Allowing the distribution to read the bucket…"
aws s3api put-bucket-policy --bucket "$BUCKET" --policy "$(cat <<JSON
{
  "Version": "2012-10-17",
  "Statement": [{
    "Sid": "CloudFrontRead",
    "Effect": "Allow",
    "Principal": {"Service": "cloudfront.amazonaws.com"},
    "Action": "s3:GetObject",
    "Resource": "arn:aws:s3:::$BUCKET/*",
    "Condition": {"StringEquals": {"AWS:SourceArn": "$CF_ARN"}}
  }]
}
JSON
)"

# Save what the release script needs (keeps any other settings already there).
touch "$ENV_FILE"
for kv in "BUCKET=$BUCKET" "PREFIX=$PREFIX" "CF_DISTRIBUTION_ID=$CF_ID" "CF_DOMAIN=$CF_DOMAIN"; do
    key=${kv%%=*}
    grep -v "^$key=" "$ENV_FILE" > "$ENV_FILE.tmp" || true
    mv "$ENV_FILE.tmp" "$ENV_FILE"
    echo "$kv" >> "$ENV_FILE"
done

echo
echo "Done. Saved to $ENV_FILE."
echo "CloudFront takes a few minutes to deploy the first time."
echo
echo "  Download page (live after the first release):"
echo "  https://$CF_DOMAIN/$PREFIX/index.html"
echo
