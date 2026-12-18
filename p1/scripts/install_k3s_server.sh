#!/usr/bin/env bash
set -euo pipefail

NODE_IP="${NODE_IP:?NODE_IP env var required}"
K3S_TOKEN="${K3S_TOKEN:?K3S_TOKEN env var required}"

# Find the interface that holds our static private-network IP, regardless of
# whether the distro names it eth1, enp0s8, enp0s9, etc.
IFACE=$(ip -o -4 addr show | awk -F '[ /]+' -v ip="$NODE_IP" '$4 == ip { print $2 }')
: "${IFACE:?No interface has address ${NODE_IP}}"

# Minimal Rocky images can omit the kernel modules used by kube-proxy.
if ! modinfo xt_comment >/dev/null 2>&1 || ! modinfo xt_addrtype >/dev/null 2>&1; then
  dnf install -y "kernel-modules-extra-$(uname -r)"
fi

# K3s recommends turning firewalld off; it blocks flannel/VXLAN between nodes.
systemctl disable --now firewalld 2>/dev/null || true

echo ">>> Installing K3s server on ${NODE_IP} (iface ${IFACE})"

# Part 1 only needs node registration, so skip the optional controllers.
curl -fsSL https://get.k3s.io | K3S_TOKEN="${K3S_TOKEN}" INSTALL_K3S_SYMLINK=force \
  sh -s - server \
  --node-ip=${NODE_IP} \
  --bind-address=${NODE_IP} \
  --advertise-address=${NODE_IP} \
  --flannel-iface=${IFACE} \
  --tls-san=${NODE_IP} \
  --disable=traefik \
  --disable=metrics-server \
  --write-kubeconfig-mode=0640 \
  --write-kubeconfig-group=vagrant

# Keep kubectl on the kubeconfig that K3s refreshes when it rotates certificates.
install -d -o vagrant -g vagrant -m 0700 /home/vagrant/.kube
runuser -u vagrant -- ln -sfn /etc/rancher/k3s/k3s.yaml /home/vagrant/.kube/config

echo ">>> K3s server ready."
