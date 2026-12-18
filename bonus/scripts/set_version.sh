#!/usr/bin/env bash
# Usage: ./set_version.sh v1|v2
# Updates the image tag in the local GitLab repo clone made by setup.sh and
# pushes it, so Argo CD picks up and syncs the change automatically.
set -euo pipefail

if [[ $# -ne 1 || ( "$1" != v1 && "$1" != v2 ) ]]; then
  echo "Usage: $0 v1|v2" >&2
  exit 2
fi

VERSION="$1"
WORKDIR="${WORKDIR:-$HOME/ckannane-iot-gitlab}"
MANIFEST="deployment.yaml"

if [[ ! -d "$WORKDIR/.git" ]]; then
  echo "Run bonus/scripts/setup.sh to create the local GitLab checkout first." >&2
  exit 1
fi
if [[ -n "$(git -C "$WORKDIR" status --porcelain -- "$MANIFEST")" ]]; then
  echo "Commit or restore your edits to $MANIFEST before switching versions." >&2
  exit 1
fi
git -C "$WORKDIR" pull --ff-only

sed -i -E "s|^([[:space:]]*image: wil42/playground:)v[12]$|\1${VERSION}|" "$WORKDIR/$MANIFEST"
grep -E "^[[:space:]]*image: wil42/playground:${VERSION}$" "$WORKDIR/$MANIFEST"

if ! git -C "$WORKDIR" diff --quiet -- "$MANIFEST"; then
  git -C "$WORKDIR" commit --only -m "switch wil-playground to ${VERSION}" -- "$MANIFEST"
fi
git -C "$WORKDIR" push
