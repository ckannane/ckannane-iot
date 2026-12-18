#!/usr/bin/env bash
# Install the Part 3 tools on a Debian or Ubuntu lab VM.
set -euo pipefail

if [[ "$EUID" -ne 0 ]]; then
  exec sudo bash "$0" "$@"
fi

if ! command -v curl >/dev/null ||
   ! command -v git >/dev/null ||
   [[ ! -s /etc/ssl/certs/ca-certificates.crt ]]; then
  echo ">>> Installing base packages"
  apt-get update
  apt-get install -y ca-certificates curl git
fi

if ! command -v docker >/dev/null 2>&1; then
  echo ">>> Installing Docker"
  curl -fsSL https://get.docker.com | sh
  if [[ -n "${SUDO_USER:-}" ]]; then
    usermod -aG docker "$SUDO_USER"
    echo ">>> Log out and back in before running bootstrap.sh to pick up Docker group membership."
  fi
fi

if ! command -v k3d >/dev/null 2>&1; then
  echo ">>> Installing k3d"
  curl -fsSL https://raw.githubusercontent.com/k3d-io/k3d/main/install.sh | bash
fi

DOWNLOAD_DIR=$(mktemp -d)
trap 'rm -rf -- "$DOWNLOAD_DIR"' EXIT

if ! command -v kubectl >/dev/null 2>&1; then
  # Match the Kubernetes minor version that k3d uses for new clusters.
  K3S_MINOR=$(k3d version | sed -nE 's/^k3s version v([0-9]+\.[0-9]+)\..*/\1/p')
  : "${K3S_MINOR:?Could not read the k3d Kubernetes version}"
  KUBECTL_VERSION=$(curl -fsSL "https://dl.k8s.io/release/stable-${K3S_MINOR}.txt")
  KUBECTL_URL="https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/amd64/kubectl"
  echo ">>> Installing kubectl ${KUBECTL_VERSION}"
  curl -fsSL "$KUBECTL_URL" -o "$DOWNLOAD_DIR/kubectl"
  CHECKSUM=$(curl -fsSL "${KUBECTL_URL}.sha256")
  printf '%s  %s\n' "$CHECKSUM" "$DOWNLOAD_DIR/kubectl" | sha256sum --check
  install -m 0755 "$DOWNLOAD_DIR/kubectl" /usr/local/bin/kubectl
fi

if ! command -v argocd >/dev/null 2>&1; then
  echo ">>> Installing Argo CD CLI"
  curl -fsSL https://github.com/argoproj/argo-cd/releases/latest/download/argocd-linux-amd64 \
    -o "$DOWNLOAD_DIR/argocd"
  install -m 0755 "$DOWNLOAD_DIR/argocd" /usr/local/bin/argocd
fi

echo ">>> All tools installed: docker, kubectl, k3d, argocd."
