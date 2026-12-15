#!/usr/bin/env bash
# Deploys the upload-triggered function to the human-owned project (P4-01, P4-02). ELIJAH RUNS THIS, not an agent:
# CLAUDE.md keeps cloud resources, IAM and billing with him. It uses his own gcloud login; no key file is read or written (A7).
#
# It builds ../Dockerfile on Cloud Build (no local Docker needed), runs it as the Cloud Run service amphion-process-upload,
# and creates, once, the Eventarc trigger that sends the bucket's "object finalized" events to it. The container holds the
# analysis stack and the Demucs model, which a plain function source deploy cannot build (#64, decided 2026-12-09).
#
# Before the first run he needs to have, once (see README.md, "Setup only Elijah can do"):
#   - logged in:  gcloud auth login   (an account allowed to deploy to Cloud Run and create Eventarc triggers)
#   - a service account for the function, with the roles listed in README.md
#   - the Cloud Run, Cloud Build, Eventarc and Artifact Registry APIs enabled
#
#   BUCKET=<the Firebase Storage bucket> SERVICE_ACCOUNT=<function service account email> ./deploy.sh
#
# Optional: PROJECT (default amphion-e368e), REGION (default us-central1, same as Firestore and Storage), MEMORY, CPU, TIMEOUT.
set -euo pipefail

PROJECT="${PROJECT:-amphion-e368e}"
REGION="${REGION:-us-central1}"
: "${BUCKET:?Set BUCKET to the Firebase Storage bucket name, shown in the Firebase console under Storage}"
: "${SERVICE_ACCOUNT:?Set SERVICE_ACCOUNT to the service account email the function runs as}"
MEMORY="${MEMORY:-16Gi}"   # peak 2.9 to 4.1 GB measured (RC-07-song-limit-4-05.md), plus /tmp in memory; 16 GiB as tested with 8 vCPU
CPU="${CPU:-8}"            # 4 vCPU would time out on a 4:05 song (docs/decisions/RC-08-cloud-processing-time.md)
TIMEOUT="${TIMEOUT:-540}"  # seconds; a run killed at the timeout is failed by the watchdog (deploy_watchdog.sh, P4-04)

here="$(cd "$(dirname "$0")" && pwd)"
service=amphion-process-upload
trigger=amphion-upload-finalized

# The source is pipeline/ (the Dockerfile's folder). .gcloudignore keeps tests, tools and local environments out.
gcloud run deploy "$service" \
  --project="$PROJECT" \
  --region="$REGION" \
  --source="$here/.." \
  --service-account="$SERVICE_ACCOUNT" \
  --memory="$MEMORY" \
  --cpu="$CPU" \
  --timeout="$TIMEOUT" \
  --concurrency=1 \
  --max-instances=5 \
  --no-allow-unauthenticated

# Eventarc calls the service as SERVICE_ACCOUNT, so that account (and only it) may invoke it.
gcloud run services add-iam-policy-binding "$service" \
  --project="$PROJECT" --region="$REGION" \
  --member="serviceAccount:$SERVICE_ACCOUNT" --role=roles/run.invoker

if ! gcloud eventarc triggers describe "$trigger" --project="$PROJECT" --location="$REGION" >/dev/null 2>&1; then
  gcloud eventarc triggers create "$trigger" \
    --project="$PROJECT" \
    --location="$REGION" \
    --destination-run-service="$service" \
    --destination-run-region="$REGION" \
    --event-filters="type=google.cloud.storage.object.v1.finalized" \
    --event-filters="bucket=$BUCKET" \
    --service-account="$SERVICE_ACCOUNT"
fi

# Eventarc's Pub/Sub subscription has a 10 s acknowledgement deadline, so a run that takes longer gets the same event
# again and again while it works (seen on the first real upload: five runs of one song). 600 s is the maximum and is
# longer than the 540 s run timeout. A duplicate that still arrives is handled by results.py.
sub="$(gcloud eventarc triggers describe "$trigger" --project="$PROJECT" --location="$REGION" \
  --format='value(transport.pubsub.subscription)')"
gcloud pubsub subscriptions update "$sub" --project="$PROJECT" --ack-deadline=600
