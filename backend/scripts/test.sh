#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -n "${JAVA_HOME:-}" ]]; then export PATH="$JAVA_HOME/bin:$PATH"; fi
# Use a dedicated demo project. Do not select or contact a production project.
unset FIREBASE_TOKEN GOOGLE_APPLICATION_CREDENTIALS FIREBASE_CONFIG
export XDG_CONFIG_HOME="$PWD/.firebase-tools" FIREBASE_EMULATORS_PATH="$PWD/.emulator-cache"
export CI=1 FIREBASE_CLI_DISABLE_UPDATE_CHECK=true
# Discovery imports the full SDK and can be slow on shared CI filesystems.
export FUNCTIONS_DISCOVERY_TIMEOUT="${FUNCTIONS_DISCOVERY_TIMEOUT:-120}"
if [[ "${1:-}" == "--start" ]]; then
  exec ./node_modules/.bin/firebase emulators:start --project demo-rescue27 \
    --only auth,firestore,storage,functions,hosting
fi
exec ./node_modules/.bin/firebase emulators:exec --project demo-rescue27 \
  --only auth,firestore,storage,functions,hosting "node --test --test-concurrency=1 test/*.test.js"
