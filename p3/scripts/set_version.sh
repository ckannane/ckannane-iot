#!/usr/bin/env bash
# Usage: ./set_version.sh v1|v2
# Updates the image tag in confs/app/deployment.yaml and pushes to GitHub so
# Argo CD picks up and syncs the change automatically.
set -euo pipefail

VERSION="${1:?usage: set_version.sh v1|v2}"
REPO="$(dirname "$0")/../.."
FILE="$(dirname "$0")/../confs/app/deployment.yaml"

# Catch up with GitHub first, so a commit pushed from another machine can't
# make our push get rejected.
git -C "$REPO" pull --rebase --autostash

sed -i -E "s#(image: wil42/playground:)v[0-9]+#\1${VERSION}#" "$FILE"
grep image "$FILE"

git -C "$REPO" add p3/confs/app/deployment.yaml
git -C "$REPO" commit -m "p3: switch wil-playground to ${VERSION}"
git -C "$REPO" push
