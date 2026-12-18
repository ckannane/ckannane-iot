#!/usr/bin/env bash
set -euo pipefail

NODE_IP="${NODE_IP:?NODE_IP env var required}"
IFACE=$(ip -o -4 addr show | awk -F '[ /]+' -v ip="$NODE_IP" '$4 == ip { print $2 }')
: "${IFACE:?No interface has address ${NODE_IP}}"

# Minimal Rocky images can omit the kernel modules used by kube-proxy.
if ! modinfo xt_comment >/dev/null 2>&1 || ! modinfo xt_addrtype >/dev/null 2>&1; then
  dnf install -y "kernel-modules-extra-$(uname -r)"
fi

# K3s recommends turning firewalld off on RHEL-family distros.
systemctl disable --now firewalld 2>/dev/null || true

echo ">>> Installing K3s server (with built-in Traefik ingress) on ${NODE_IP} (iface ${IFACE})"

curl -fsSL https://get.k3s.io | INSTALL_K3S_SYMLINK=force \
  sh -s - server \
  --node-ip=${NODE_IP} \
  --bind-address=${NODE_IP} \
  --advertise-address=${NODE_IP} \
  --flannel-iface=${IFACE} \
  --tls-san=${NODE_IP} \
  --write-kubeconfig-mode=0640 \
  --write-kubeconfig-group=vagrant

# Link to the kubeconfig that K3s keeps current.
install -d -o vagrant -g vagrant -m 0700 /home/vagrant/.kube
runuser -u vagrant -- ln -sfn /etc/rancher/k3s/k3s.yaml /home/vagrant/.kube/config

# K3s watches this directory and auto-applies any manifest dropped into it,
# both on first boot and on every subsequent `vagrant provision`.
echo ">>> Deploying the three applications + ingress"
mkdir -p /var/lib/rancher/k3s/server/manifests
cp /tmp/confs/{app-one,app-two,app-three,ingress}.yaml /var/lib/rancher/k3s/server/manifests/

echo ">>> K3s server ready."
