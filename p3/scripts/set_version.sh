#!/usr/bin/env bash
# Usage: ./set_version.sh v1|v2
# Updates deployment.yaml in the separate repository watched by Argo CD.
set -euo pipefail

if [[ $# -ne 1 || ( "$1" != v1 && "$1" != v2 ) ]]; then
  echo "Usage: $0 v1|v2" >&2
  exit 2
fi

VERSION="$1"
APPLICATION="$(dirname "$0")/../confs/argocd-application.yaml"
REPO_URL=$(awk '$1 == "repoURL:" { print $2; exit }' "$APPLICATION")
BRANCH=$(awk '$1 == "targetRevision:" { print $2; exit }' "$APPLICATION")
WORKDIR="${IOT_APP_WORKDIR:-$HOME/agimi-iot-deploy}"
MANIFEST=deployment.yaml

if [[ -z "$REPO_URL" || -z "$BRANCH" ]]; then
  echo "Set repoURL and targetRevision in $APPLICATION first." >&2
  exit 1
fi

if [[ ! -e "$WORKDIR" ]]; then
  git clone --branch "$BRANCH" -- "$REPO_URL" "$WORKDIR"
fi
cd "$WORKDIR"

if [[ ! -e .git || $(git remote get-url origin 2>/dev/null) != "$REPO_URL" ||
      $(git branch --show-current) != "$BRANCH" ]]; then
  printf 'Use a checkout of %s on branch %s at %s.\n' "$REPO_URL" "$BRANCH" "$WORKDIR" >&2
  exit 1
fi

PUSH_URL=$(git remote get-url --push --all origin)
if [[ "$PUSH_URL" != "$REPO_URL" &&
      ( "$REPO_URL" != https://github.com/* || "$PUSH_URL" != "git@github.com:${REPO_URL#https://github.com/}" ) ]]; then
  printf 'Set the push URL for origin to the deployment repository at %s.\n' "$REPO_URL" >&2
  exit 1
fi

# Serialize updates when two version commands use the same checkout.
exec 9>"$(git rev-parse --git-path iot-version.lock)"
if ! flock -n 9; then
  echo "Another version switch is using $WORKDIR." >&2
  exit 1
fi

if [[ -n "$(git status --porcelain -- "$MANIFEST")" ]]; then
  echo "Commit or restore your edits to $MANIFEST before switching versions." >&2
  exit 1
fi
GIT_TERMINAL_PROMPT=0 git pull --ff-only origin "refs/heads/$BRANCH"

IMAGE_PATTERN='^([[:space:]]*image: wil42/playground:)v[12]$'
if ! grep -Eq "$IMAGE_PATTERN" "$MANIFEST"; then
  echo "Expected a wil42/playground:v1 or :v2 image in $MANIFEST." >&2
  exit 1
fi

if ! grep -Eq "^[[:space:]]*image: wil42/playground:${VERSION}$" "$MANIFEST"; then
  git var GIT_AUTHOR_IDENT >/dev/null
  git var GIT_COMMITTER_IDENT >/dev/null
  sed -i -E "s|$IMAGE_PATTERN|\1${VERSION}|" "$MANIFEST"
  git commit --only -m "Switch wil-playground to ${VERSION}" -- "$MANIFEST"
fi
if [[ $(git rev-parse HEAD) == "$(git rev-parse FETCH_HEAD)" ]]; then
  printf '%s is already published on %s.\n' "$VERSION" "$BRANCH"
elif ! GIT_TERMINAL_PROMPT=0 git push origin "HEAD:refs/heads/$BRANCH"; then
  printf 'The commit is saved in %s. Check GitHub access and rerun the same command.\n' "$WORKDIR" >&2
  exit 1
fi
