#!/usr/bin/env bash
set -euo pipefail

NODE_IP="${NODE_IP:?NODE_IP env var required}"
SERVER_IP="${SERVER_IP:?SERVER_IP env var required}"
K3S_TOKEN="${K3S_TOKEN:?K3S_TOKEN env var required}"

IFACE=$(ip -o -4 addr show | awk -F '[ /]+' -v ip="$NODE_IP" '$4 == ip { print $2 }')
: "${IFACE:?No interface has address ${NODE_IP}}"

# Minimal Rocky images can omit the kernel modules used by kube-proxy.
if ! modinfo xt_comment >/dev/null 2>&1 || ! modinfo xt_addrtype >/dev/null 2>&1; then
  dnf install -y "kernel-modules-extra-$(uname -r)"
fi

systemctl disable --now firewalld 2>/dev/null || true

echo ">>> Installing K3s agent on ${NODE_IP} (iface ${IFACE}), joining ${SERVER_IP}"

curl -fsSL https://get.k3s.io | \
  K3S_URL="https://${SERVER_IP}:6443" \
  K3S_TOKEN="${K3S_TOKEN}" \
  INSTALL_K3S_SYMLINK=force \
  sh -s - agent --node-ip="${NODE_IP}" --flannel-iface="${IFACE}"

echo ">>> K3s agent ready."
