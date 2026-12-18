#!/usr/bin/env bash
# Adds a local GitLab (namespace 'gitlab') to the Part 3 k3d lab, together with
# the PostgreSQL, Valkey and Garage services the chart no longer bundles, pushes
# the app manifests to a repo on it, and points Argo CD at that repo instead of
# GitHub. Run after p3/scripts/install.sh; creates the Part 3 cluster if needed.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
CLUSTER_NAME="iot-cluster"
GITLAB_HOST="gitlab.k3d.local"
REPO_NAME="ckannane-iot"
WORKDIR="${WORKDIR:-$HOME/${REPO_NAME}-gitlab}"

HELM_VERSION=$(helm version --template '{{.Version}}' 2>/dev/null || true)
HELM_MAJOR="${HELM_VERSION%%.*}"
if [[ -z "$HELM_MAJOR" || "${HELM_MAJOR#v}" -lt 4 ]]; then
  echo ">>> Installing Helm 4"
  curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-4 | bash
  # Keep Helm executable by the lab user even under a restrictive umask.
  sudo chmod 0755 "${HELM_INSTALL_DIR:-/usr/local/bin}/helm"
fi

if k3d cluster list "$CLUSTER_NAME" >/dev/null 2>&1; then
  k3d cluster start "$CLUSTER_NAME" --wait --timeout 5m
else
  echo ">>> Part 3 cluster not found, bootstrapping it first"
  bash "${HERE}/../../p3/scripts/bootstrap.sh"
fi

echo ">>> Exposing Traefik (port 80) on the k3d load balancer"
if ! docker port "k3d-${CLUSTER_NAME}-serverlb" 80 >/dev/null 2>&1; then
  k3d cluster edit "${CLUSTER_NAME}" --port-add "80:80@loadbalancer"
fi

KUBECONFIG=$(mktemp)
export KUBECONFIG
trap 'rm -f -- "$KUBECONFIG"' EXIT
k3d kubeconfig get "$CLUSTER_NAME" > "$KUBECONFIG"
echo ">>> Waiting for the K3s API"
if ! timeout 120s bash -c '
  until kubectl get --raw=/readyz --request-timeout=5s >/dev/null 2>&1; do
    sleep 2
  done
'; then
  echo "The K3s API did not become ready within 120 seconds." >&2
  exit 1
fi

if ! kubectl -n argocd get deployment argocd-server >/dev/null 2>&1; then
  bash "${HERE}/../../p3/scripts/bootstrap.sh"
fi

echo ">>> Resolving ${GITLAB_HOST} to this machine"
grep -q " ${GITLAB_HOST}$" /etc/hosts || \
  echo "127.0.0.1 ${GITLAB_HOST}" | sudo tee -a /etc/hosts >/dev/null

echo ">>> Creating gitlab namespace"
kubectl create namespace gitlab --dry-run=client -o yaml | kubectl apply -f -

# Random hex without SIGPIPE surprises under 'set -o pipefail'.
randhex() { od -An -N"$1" -tx1 /dev/urandom | tr -d ' \n'; }

echo ">>> Deploying PostgreSQL, Valkey and Garage (no longer bundled since chart v10)"
if ! kubectl -n gitlab get secret gitlab-postgres >/dev/null 2>&1; then
  kubectl -n gitlab create secret generic gitlab-postgres \
    --from-literal=password="$(randhex 16)"
fi
if ! kubectl -n gitlab get secret gitlab-garage-config >/dev/null 2>&1; then
  kubectl -n gitlab create secret generic gitlab-garage-config \
    --from-file=garage.toml=<(sed "s/RPC_SECRET/$(randhex 32)/" "${HERE}/../confs/garage.toml")
fi
kubectl apply -f "${HERE}/../confs/gitlab-deps.yaml"
kubectl -n gitlab rollout status statefulset/gitlab-postgres --timeout=600s
kubectl -n gitlab rollout status deployment/gitlab-valkey   --timeout=600s
kubectl -n gitlab rollout status statefulset/gitlab-garage  --timeout=600s

echo ">>> Configuring Garage: layout, access key and GitLab's buckets"
garage_cli() { kubectl -n gitlab exec gitlab-garage-0 -- /garage "$@"; }
DEADLINE=$((SECONDS + 120))
until GARAGE_STATUS=$(garage_cli status 2>/dev/null); do
  if (( SECONDS >= DEADLINE )); then
    echo "Garage did not become ready. Check the gitlab-garage-0 pod logs." >&2
    exit 1
  fi
  sleep 3
done
if [[ "$GARAGE_STATUS" == *"NO ROLE ASSIGNED"* ]]; then
  NODE_ID=$(garage_cli node id -q | cut -d@ -f1)
  garage_cli layout assign -z dc1 -c 5G "${NODE_ID}"
  garage_cli layout apply --version 1
fi
garage_cli key info gitlab >/dev/null 2>&1 || garage_cli key create gitlab >/dev/null
KEY_INFO=$(garage_cli key info gitlab --show-secret)
S3_KEY=$(awk '/Key ID/ {print $NF}' <<<"${KEY_INFO}")
S3_SECRET=$(awk '/Secret key/ {print $NF}' <<<"${KEY_INFO}")
for bucket in gitlab-artifacts git-lfs gitlab-uploads gitlab-packages gitlab-mr-diffs \
              gitlab-terraform-state gitlab-ci-secure-files gitlab-dependency-proxy \
              gitlab-pages gitlab-backups tmp gitlab-agent-plan-content gitlab-ci-catalog-bundles; do
  garage_cli bucket create "${bucket}" >/dev/null 2>&1 || true
  garage_cli bucket allow --read --write --owner "${bucket}" --key gitlab >/dev/null
done

S3_HOST="gitlab-garage.gitlab.svc.cluster.local:3900"
kubectl -n gitlab create secret generic gitlab-object-storage --from-literal=config="provider: AWS
region: garage
aws_access_key_id: ${S3_KEY}
aws_secret_access_key: ${S3_SECRET}
endpoint: \"http://${S3_HOST}\"
path_style: true
" --dry-run=client -o yaml | kubectl apply -f -
kubectl -n gitlab create secret generic gitlab-object-storage-s3cmd --from-literal=config="[default]
access_key = ${S3_KEY}
secret_key = ${S3_SECRET}
bucket_location = garage
host_base = ${S3_HOST}
host_bucket = ${S3_HOST}
use_https = False
signature_v2 = False
" --dry-run=client -o yaml | kubectl apply -f -

echo ">>> Installing GitLab from the official Helm chart (10-20 minutes on first install)"
helm repo add gitlab https://charts.gitlab.io/ --force-update
helm upgrade --install gitlab gitlab/gitlab \
  -n gitlab \
  -f "${HERE}/../confs/values.yaml" \
  --timeout 600s

kubectl -n gitlab wait --for=condition=Complete jobs \
  -l app=migrations,release=gitlab --timeout=1800s

# The prepared defense VM pauses these services until the bonus demonstration.
kubectl -n gitlab scale deployment -l 'release=gitlab,app in (webservice,sidekiq)' --replicas=1

# Not 'rollout status': it gives up at the Deployment's 10-minute progress
# deadline, and a first install waits that long for the database migrations.
kubectl -n gitlab wait --for=condition=Available deployment/gitlab-webservice-default --timeout=1800s
DEADLINE=$((SECONDS + 300))
until curl -fsS --max-time 10 -o /dev/null "http://${GITLAB_HOST}/users/sign_in"; do
  if (( SECONDS >= DEADLINE )); then
    echo "GitLab did not respond at http://${GITLAB_HOST}. Check the gitlab ingress and webservice." >&2
    exit 1
  fi
  echo "    waiting for http://${GITLAB_HOST} ..."
  sleep 10
done

ROOT_PASS=$(kubectl -n gitlab get secret gitlab-gitlab-initial-root-password \
  -o jsonpath='{.data.password}' | base64 -d)

echo ">>> Pushing the app manifests to http://${GITLAB_HOST}/root/${REPO_NAME}"
# GitLab creates the project on first push into the user's namespace.
if [ ! -d "${WORKDIR}/.git" ]; then
  mkdir -p "${WORKDIR}"
  cp "${HERE}/../confs/app/"*.yaml "${WORKDIR}/"
  git -C "${WORKDIR}" init -q -b main
  git -C "${WORKDIR}" config user.name  "ckannane"
  git -C "${WORKDIR}" config user.email "ckannane@${GITLAB_HOST}"
  git -C "${WORKDIR}" add deployment.yaml service.yaml
  git -C "${WORKDIR}" commit -q -m "wil-playground v1"
  git -C "${WORKDIR}" remote add origin \
    "http://root:${ROOT_PASS}@${GITLAB_HOST}/root/${REPO_NAME}.git"
fi
git -C "${WORKDIR}" push -u origin main

echo ">>> Giving Argo CD read access to the GitLab repo"
kubectl -n argocd create secret generic gitlab-repo \
  --from-literal=type=git \
  --from-literal=url="http://gitlab-webservice-default.gitlab.svc:8181/root/${REPO_NAME}.git" \
  --from-literal=username=root \
  --from-literal=password="${ROOT_PASS}" \
  --dry-run=client -o yaml \
  | kubectl label --local -f - argocd.argoproj.io/secret-type=repository -o yaml \
  | kubectl apply -f -

echo ">>> Switching the Argo CD Application from GitHub to GitLab"
kubectl apply -f "${HERE}/../confs/argocd-application.yaml"
GITLAB_REVISION=$(git -C "${WORKDIR}" rev-parse main)
kubectl -n argocd wait application/wil-playground \
  --for=jsonpath='{.status.sync.revision}'="$GITLAB_REVISION" --timeout=300s
kubectl -n argocd wait application/wil-playground \
  --for=jsonpath='{.status.sync.status}'=Synced --timeout=300s
kubectl -n dev rollout status deployment/wil-playground --timeout=300s

echo
echo ">>> Done."
echo "    GitLab UI:   http://${GITLAB_HOST}  (user: root)"
echo "    To view the initial password, run this in a private terminal:"
echo "    kubectl --context k3d-${CLUSTER_NAME} -n gitlab get secret gitlab-gitlab-initial-root-password -o jsonpath='{.data.password}' | base64 -d"
echo "    Repo clone:  ${WORKDIR}"
echo "    App:         curl http://localhost:8888/"
echo "    Switch tag:  ${HERE}/set_version.sh v2"
