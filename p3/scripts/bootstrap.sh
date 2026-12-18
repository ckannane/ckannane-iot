#!/usr/bin/env bash
# Creates the k3d cluster, the argocd/dev namespaces, installs Argo CD and
# points it at our GitHub repo so it deploys wil42/playground into dev.
set -euo pipefail

CLUSTER_NAME="iot-cluster"

if ! docker info >/dev/null 2>&1; then
  echo "Docker is unavailable. Check that Docker is running and this session can access it." >&2
  exit 1
fi

if k3d cluster list "$CLUSTER_NAME" >/dev/null 2>&1; then
  echo ">>> Using existing k3d cluster '$CLUSTER_NAME'"
  k3d cluster start "$CLUSTER_NAME" --wait --timeout 5m
else
  echo ">>> Creating k3d cluster '$CLUSTER_NAME'"
  k3d cluster create "$CLUSTER_NAME" --port "8888:8888@loadbalancer" --wait --timeout 5m
fi

# Use this cluster even when another kubectl context is active.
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

echo ">>> Creating namespaces"
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl create namespace dev    --dry-run=client -o yaml | kubectl apply -f -

echo ">>> Installing Argo CD"
# Server-side apply: some Argo CD CRDs (ApplicationSet) are too large for the
# annotation a client-side apply writes.
kubectl apply -n argocd --server-side --force-conflicts \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl -n argocd rollout status deployment/argocd-server --timeout=300s

echo ">>> Deploying the GitHub manifests through Argo CD"
kubectl apply -f "$(dirname "$0")/../confs/argocd-application.yaml"
APPLICATION=application/wil-playground
REPO_URL=$(kubectl -n argocd get "$APPLICATION" -o jsonpath='{.spec.source.repoURL}')
TARGET_REVISION=$(kubectl -n argocd get "$APPLICATION" -o jsonpath='{.spec.source.targetRevision}')
# A rerun may still show Synced for the previously selected Git revision.
kubectl -n argocd wait "$APPLICATION" \
  --for=jsonpath='{.status.sync.comparedTo.source.repoURL}'="$REPO_URL" --timeout=300s
kubectl -n argocd wait "$APPLICATION" \
  --for=jsonpath='{.status.sync.comparedTo.source.targetRevision}'="$TARGET_REVISION" --timeout=300s
kubectl -n argocd wait "$APPLICATION" \
  --for=jsonpath='{.status.sync.status}'=Synced --timeout=300s
kubectl -n dev rollout status deployment/wil-playground --timeout=300s
curl -fsS --max-time 5 --retry 10 --retry-all-errors --retry-delay 1 -o /dev/null http://localhost:8888/

echo ">>> Access Argo CD UI with: kubectl --context k3d-${CLUSTER_NAME} -n argocd port-forward svc/argocd-server 8080:443"
echo ">>> Argo CD initial password: argocd admin initial-password --context k3d-${CLUSTER_NAME} -n argocd"
echo ">>> Access the app with:   curl http://localhost:8888/"
