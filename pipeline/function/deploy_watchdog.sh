#!/usr/bin/env bash
# Deploys the watchdog that marks songs stuck in Processing as Failed (P4-04), and the Cloud Scheduler job that calls it.
# ELIJAH RUNS THIS, not an agent: cloud resources, IAM and billing are his (CLAUDE.md). No key file is read or written (A7).
#
# Before the first run, once (README.md, "The watchdog"):
#   - the function's service account from deploy.sh (it reads and updates song records and deletes leftover uploads)
#   - a service account for the scheduler, allowed to invoke the watchdog (roles/run.invoker on it; granted below)
#   - the Cloud Scheduler API enabled, and the index in firebase/firestore.indexes.json deployed
#     (from firebase/: npx firebase deploy --only firestore:indexes --project amphion-e368e)
#
#   BUCKET=<Firebase Storage bucket> SERVICE_ACCOUNT=<function service account> SCHEDULER_ACCOUNT=<scheduler account> ./deploy_watchdog.sh
set -euo pipefail

PROJECT="${PROJECT:-amphion-e368e}"
REGION="${REGION:-us-central1}"
: "${BUCKET:?Set BUCKET to the Firebase Storage bucket name}"
: "${SERVICE_ACCOUNT:?Set SERVICE_ACCOUNT to the function service account email}"
: "${SCHEDULER_ACCOUNT:?Set SCHEDULER_ACCOUNT to the service account Cloud Scheduler calls the watchdog as}"
SCHEDULE="${SCHEDULE:-*/10 * * * *}"   # every 10 minutes; a song is failed after 30 minutes without a change

here="$(cd "$(dirname "$0")" && pwd)"

gcloud functions deploy amphion-watchdog \
  --gen2 \
  --project="$PROJECT" \
  --region="$REGION" \
  --runtime=python310 \
  --source="$here" \
  --entry-point=on_watchdog \
  --trigger-http \
  --no-allow-unauthenticated \
  --service-account="$SERVICE_ACCOUNT" \
  --set-env-vars="UPLOAD_BUCKET=$BUCKET" \
  --memory=256Mi \
  --timeout=300s \
  --max-instances=1

url="$(gcloud functions describe amphion-watchdog --gen2 --project="$PROJECT" --region="$REGION" --format='value(serviceConfig.uri)')"

gcloud functions add-invoker-policy-binding amphion-watchdog \
  --gen2 --project="$PROJECT" --region="$REGION" --member="serviceAccount:$SCHEDULER_ACCOUNT"

gcloud scheduler jobs create http amphion-watchdog \
  --project="$PROJECT" \
  --location="$REGION" \
  --schedule="$SCHEDULE" \
  --uri="$url" \
  --http-method=POST \
  --oidc-service-account-email="$SCHEDULER_ACCOUNT" \
  --oidc-token-audience="$url"
