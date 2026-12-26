#!/bin/bash
# Builds a development copy to .build/stoker, signed so that it may start virtual machines.
set -euo pipefail
cd "$(dirname "$0")/.."; export PATH="$HOME/.blood/bin:$PATH"
mkdir -p .build
blood build stoker.main --dev -o .build/stoker
codesign -s - -f --entitlements scripts/stoker.entitlements .build/stoker
