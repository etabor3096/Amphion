# The upload function's container (P4-02): the P1 analysis stack, the Demucs model and the function code, run on Cloud Run.
# Built by Cloud Build from this folder when Elijah runs function/deploy.sh (`gcloud run deploy --source`); nobody needs Docker
# locally. The install steps are the same as the Python CI job (.github/workflows/python-tests.yml), which runs the pipeline
# tests on Linux with these pins. Chosen over a plain function source deploy by Elijah on 2026-12-09 (#64): madmom has to be
# compiled from git after its build tools are installed, and the model is built into the image instead of downloaded at start.
FROM python:3.10-slim-bookworm

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1 \
    TORCH_HOME=/opt/torch

# ffmpeg decodes M4A (librosa falls back to it); git and a compiler build madmom from its pinned commit.
RUN apt-get update \
 && apt-get install -y --no-install-recommends ffmpeg libsndfile1 git build-essential \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /app

COPY requirements-build.txt requirements.txt ./
COPY function/requirements.txt function-requirements.txt
# The CPU build of the pinned torch first (the default Linux wheel pulls several GB of GPU libraries), then madmom's build
# tools, then the stack without build isolation, as in README.md and CI. Then the function's own libraries.
# The base image's pip (23.0) cannot read the PyTorch index's package names and falls back to building packages from
# source, which fails; CI has a newer pip. So upgrade pip first.
RUN pip install --upgrade pip \
 && pip install "$(grep -oE '^torch==[0-9.]+' requirements.txt)" --index-url https://download.pytorch.org/whl/cpu \
 && pip install -r requirements-build.txt \
 && pip install --no-build-isolation -r requirements.txt \
 && pip install -r function-requirements.txt

# The separation model (about 55 MB) goes into the image, so a cold start does not download it.
RUN python -c "from demucs.pretrained import get_model; get_model('htdemucs_6s')"
# From here on the model comes from the image only: no Hugging Face check at each run (it answered 429 on the first
# real uploads).
ENV HF_HUB_OFFLINE=1

COPY rc20.schema.json confidence.json ./
COPY amphion_pipeline ./amphion_pipeline
COPY function/*.py ./

# The guitar and bass note models (about 100 MB each), at the revision pinned in note_model.py, go into the image too. This one step
# may download; HF_HUB_OFFLINE above still holds when the service runs.
RUN HF_HUB_OFFLINE=0 python -c "from amphion_pipeline.note_model import WEIGHTS, weights_path; [weights_path(i) for i in WEIGHTS]"

# Cloud Run sets PORT. Eventarc delivers the Storage event as a CloudEvent over HTTP.
CMD exec functions-framework --target=on_upload --signature-type=cloudevent --port="${PORT:-8080}"
