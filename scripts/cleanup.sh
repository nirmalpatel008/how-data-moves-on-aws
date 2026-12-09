#!/usr/bin/env bash
# ------------------------------------------------------------------
# Deletes everything the console labs created, so nothing keeps costing you.
# Run this in AWS CloudShell when you're done.
# It prints each step. "not found" just means it was already gone.
# ------------------------------------------------------------------
set -uo pipefail

REGION="${AWS_REGION:-ap-south-1}"
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
BUCKET="how-data-moves-${ACCOUNT_ID}-${REGION}"
ROLE_NAME="GlueDemoRole"
DATABASE="canteen_db"
CRAWLER="canteen-raw-crawler"

step() {  # step "label" command...
  local label="$1"; shift
  local out
  if out=$("$@" 2>&1); then
    echo "  ok        $label"
  elif echo "$out" | grep -qE "EntityNotFound|NoSuchEntity|NoSuchBucket|not found|does not exist"; then
    echo "  not found $label"
  else
    echo "  FAILED    $label"
    echo "            $(echo "$out" | tail -1)"
  fi
}

echo "Glue jobs that use $ROLE_NAME (any name):"
JOBS=$(aws glue get-jobs --region "$REGION" \
  --query "Jobs[?contains(Role, '$ROLE_NAME')].Name" --output text 2>/dev/null | tr -d '\r')
if [ -z "$JOBS" ] || [ "$JOBS" = "None" ]; then
  echo "  none"
else
  for J in $JOBS; do step "job $J" aws glue delete-job --job-name "$J" --region "$REGION"; done
fi

echo "Glue crawler and database:"
step "crawler $CRAWLER" aws glue delete-crawler --name "$CRAWLER" --region "$REGION"
step "database $DATABASE (and its tables)" aws glue delete-database --name "$DATABASE" --region "$REGION"

echo "IAM role:"
aws iam delete-role-policy --role-name "$ROLE_NAME" --policy-name DemoBucketAccess >/dev/null 2>&1
for P in service-role/AWSGlueServiceRole AmazonS3FullAccess; do
  aws iam detach-role-policy --role-name "$ROLE_NAME" --policy-arn "arn:aws:iam::aws:policy/$P" >/dev/null 2>&1
done
step "role $ROLE_NAME" aws iam delete-role --role-name "$ROLE_NAME"

echo "S3 bucket (and every file in it):"
step "bucket $BUCKET" aws s3 rb "s3://$BUCKET" --force

echo
echo "Done. Anything marked FAILED is still there: delete it in the console."
