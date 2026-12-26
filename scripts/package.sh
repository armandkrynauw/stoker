#!/bin/bash
# Builds what a release holds: .build/release/Stoker.zip and its checksum. The updater only takes an app that a certificate signed.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/bundle.sh
signed="$(codesign -dv .build/Stoker.app 2>&1)"
if ! [[ "$signed" =~ TeamIdentifier=[A-Z0-9]{10} ]]; then echo "A release needs a certificate to sign with." >&2; exit 1; fi
rm -rf .build/release; mkdir -p .build/release
ditto -c -k --keepParent .build/Stoker.app .build/release/Stoker.zip
cd .build/release; shasum -a 256 Stoker.zip | tee SHA256SUMS
