#!/bin/bash
# Everything a change must pass. CI runs this and nothing else.
set -euo pipefail
cd "$(dirname "$0")/.."; export PATH="$HOME/.blood/bin:$PATH"
blood pkg fetch
blood check --all-errors
blood test & test=$!
blood lint & lint=$!
./scripts/bundle.sh & bundle=$!
wait "$test"; wait "$lint"; wait "$bundle"
if security find-identity -v -p codesigning | grep '^ *1)' >/dev/null; then ./tests/update.sh; else echo "Skipped tests/update.sh: it needs a certificate to sign with."; fi
