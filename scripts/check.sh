#!/bin/bash
# Everything a change must pass. CI runs this and nothing else.
set -euo pipefail
cd "$(dirname "$0")/.."; export PATH="$HOME/.blood/bin:$PATH"
blood pkg fetch
blood check --all-errors
BLOOD_TEST_VM=1 blood test & test=$! # Only tests that touch the disk are compiled to native code.
blood lint & lint=$!
wait "$test"; wait "$lint"
# The optimised app and its updater take the longest and need a certificate, so they are checked on a developer's Mac and before every release.
if security find-identity -v -p codesigning | grep '^ *1)' >/dev/null; then ./scripts/bundle.sh; ./tests/update.sh; else echo "Skipped the release build and tests/update.sh: they need a certificate to sign with."; fi
