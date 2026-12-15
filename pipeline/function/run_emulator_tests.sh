#!/usr/bin/env bash
# Runs emulator_tests/ against the local Firebase emulators (Firestore and Cloud Storage). Needs Node 22, Java 21+ and a
# Python 3.10 environment with `pip install -r requirements-test.txt` done. Nothing here touches a real project: the emulators
# run as the demo project `demo-amphion` (P4-01, ARCHITECTURE.md A7).
#
#   PYTHON=/path/to/venv/bin/python ./run_emulator_tests.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
python_bin="${PYTHON:-python3}"
cd "$here/../../firebase"
[ -d node_modules ] || npm ci
npx firebase emulators:exec --only firestore,storage --project demo-amphion \
  "cd '$here' && '$python_bin' -m pytest emulator_tests -q"
