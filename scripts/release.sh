#!/bin/bash
# Publishes a release of main: ./scripts/release.sh patch|minor|major. The Release workflow runs this, and so can you.
set -euo pipefail
cd "$(dirname "$0")/.."
bump="${1:-}"
[ "$(git branch --show-current)" = main ] || { echo "Releases are made from main." >&2; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "Commit or remove your changes first." >&2; exit 1; }
git fetch -q --tags origin main
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || { echo "This main is not the same as GitHub's." >&2; exit 1; }
# Counted from the last tag, so a failed release does not use up a number.
last="$(git tag --list 'v*' --sort=-v:refname | sed -n 1p)"
IFS=. read -r major minor patch <<< "${last:-v0.1.0}"; major="${major#v}"
case "$bump" in
  major) next="$((major + 1)).0.0" ;;
  minor) next="$major.$((minor + 1)).0" ;;
  patch) next="$major.$minor.$((patch + 1))" ;;
  *) echo "Say which part of the version to raise: patch, minor or major." >&2; exit 1 ;;
esac
echo "$next" > VERSION
trap 'git checkout -q VERSION' EXIT
./scripts/check.sh
./scripts/package.sh
trap - EXIT
if ! git diff --quiet; then git commit -qam "release $next"; git push -q origin main; fi
# A draft first, so that no copy of Stoker finds a release without its files.
gh release create "v$next" --draft --target "$(git rev-parse HEAD)" --title "Stoker $next" --generate-notes .build/release/Stoker.zip .build/release/SHA256SUMS
gh release edit "v$next" --draft=false --latest
echo "Released $next"
