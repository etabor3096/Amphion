#!/usr/bin/env bash
# Deploys the upload-triggered function to the human-owned project (P4-01). ELIJAH RUNS THIS, not an agent:
# CLAUDE.md keeps cloud resources, IAM and billing with him. It uses his own gcloud login; no key file is read or written (A7).
#
# Before the first run he needs to have, once (see README.md, "Setup only Elijah can do"):
#   - logged in:  gcloud auth login   (an account allowed to deploy functions in the project)
#   - a service account for the function, with the roles listed in README.md
#   - the Cloud Run, Cloud Build, Eventarc and Artifact Registry APIs enabled
#
#   BUCKET=<the Firebase Storage bucket> SERVICE_ACCOUNT=<function service account email> ./deploy.sh
#
# Optional: PROJECT (default amphion-e368e), REGION (default us-central1, same as Firestore and Storage), MEMORY, TIMEOUT.
set -euo pipefail

PROJECT="${PROJECT:-amphion-e368e}"
REGION="${REGION:-us-central1}"
: "${BUCKET:?Set BUCKET to the Firebase Storage bucket name, shown in the Firebase console under Storage}"
: "${SERVICE_ACCOUNT:?Set SERVICE_ACCOUNT to the service account email the function runs as}"
MEMORY="${MEMORY:-512Mi}"    # enough for the P4-01 checks only; P4-02 needs more than 4 GB (docs/decisions/RC-07-song-limit-4-05.md)
TIMEOUT="${TIMEOUT:-540s}"   # a run killed at the timeout is failed by the watchdog (deploy_watchdog.sh, P4-04)

here="$(cd "$(dirname "$0")" && pwd)"

# The function's own folder is the source: main.py and requirements.txt must sit at its root. Tests and scripts stay out.
gcloud functions deploy amphion-process-upload \
  --gen2 \
  --project="$PROJECT" \
  --region="$REGION" \
  --runtime=python310 \
  --source="$here" \
  --entry-point=on_upload \
  --trigger-location="$REGION" \
  --trigger-event-filters="type=google.cloud.storage.object.v1.finalized" \
  --trigger-event-filters="bucket=$BUCKET" \
  --service-account="$SERVICE_ACCOUNT" \
  --memory="$MEMORY" \
  --timeout="$TIMEOUT" \
  --max-instances=5 \
  --concurrency=1 \
  --no-allow-unauthenticated
