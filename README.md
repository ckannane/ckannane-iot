# Inception of Things defense guide

The subject requires the whole project to run in a VM and lets you choose the outer hypervisor and Vagrant provider (page 4). Run all project commands inside the **Ubuntu host VM**. This setup uses QEMU/KVM for the prepared VM, VirtualBox as the Vagrant provider for Parts 1 and 2, and Docker with k3d for Part 3 and the bonus.

```text
Physical computer
└── Ubuntu host VM ← open your terminal here
    ├── Vagrant and VirtualBox → Rocky Linux guests for Parts 1 and 2
    └── Docker and k3d → Argo CD for Part 3, plus GitLab for the bonus
```

- [Start the prepared VM](#start-the-prepared-vm)
- [Copy the Vogsphere checkout into the prepared VM](#copy-the-vogsphere-checkout-into-the-prepared-vm)
- [Defense walkthrough](#defense-walkthrough)
- [Build a fresh Ubuntu VM](#build-a-fresh-ubuntu-vm)

## Start the prepared VM

On the lab computer where `iot-host-desktop` was prepared, run the launcher from the **physical computer's terminal**. It starts the VM with 5 GiB of RAM and sets up the browser tunnels. You can run it again while the VM is running.

```bash
~/goinfre/iot-desktop-vm/start-defense-vm.sh
```

Use these links in the **physical computer's browser**. They become available as the corresponding services start inside Ubuntu. The tunnels reconnect when a service restarts.

| Service | Address | Available after |
| --- | --- | --- |
| Part 3 playground | [http://127.0.0.1:18888/](http://127.0.0.1:18888/) | Part 3 deploys the app |
| Argo CD | [https://127.0.0.1:18080/](https://127.0.0.1:18080/) | Part 3 installs Argo CD |
| GitLab | [http://127.0.0.1:18081/](http://127.0.0.1:18081/) | The bonus starts GitLab |

Once Ubuntu boots, open Terminal in the VM window or connect from a second **physical** terminal. The SSH launcher uses the VM's dedicated key.

```bash
~/goinfre/iot-desktop-vm/connect-defense-vm.sh --github
```

For the desktop login and `sudo`, use `vmuser` and the temporary password in `~/goinfre/iot-desktop-vm/access/console-login.txt` on the physical computer. Read it privately.

In the **Ubuntu** terminal, enter the project directory.

```bash
cd ~/ckannane-iot
```

The prepared VM has the tools installed and both Vagrant projects provisioned. Copy the evaluation checkout into this VM before starting Part 1. To reproduce this setup on another machine, follow [Build a fresh Ubuntu VM](#build-a-fresh-ubuntu-vm).

## Copy the Vogsphere checkout into the prepared VM

For evaluation, use the checkout cloned from Vogsphere on the **physical computer**. If the evaluator has already cloned it, open a physical terminal in that checkout. Otherwise, use the full SSH clone URL supplied by the school.

```bash
git clone 'FULL_VOGSPHERE_SSH_CLONE_URL' "$HOME/vogsphere-iot"
cd "$HOME/vogsphere-iot"
```

With the prepared Ubuntu VM running, run this from the root of the cloned checkout on the **physical computer**. `git status -sb` should show a clean working tree for the evaluation. `rsync` copies the submitted files and Git history over local SSH into `~/ckannane-iot` inside Ubuntu. It keeps the VM's Vagrant state and K3s token. Files replaced or removed by the sync are saved in `~/ckannane-iot-backups` inside Ubuntu.

```bash
git status -sb
vm_dir="$HOME/goinfre/iot-desktop-vm"
ssh_transport="ssh -i '$vm_dir/access/ssh-key' -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile='$vm_dir/access/known_hosts' -p 22220"
backup_dir="/home/vmuser/ckannane-iot-backups/$(date -u +%Y%m%dT%H%M%SZ)"
checkout=$(git rev-parse --show-toplevel) &&
  rsync -aic --delete --backup --backup-dir="$backup_dir" \
    --exclude='.vagrant/' --exclude='.k3s-token' \
    -e "$ssh_transport" "$checkout/" vmuser@127.0.0.1:ckannane-iot/
```

If SSH has yet to register the VM's host key, connect once with `~/goinfre/iot-desktop-vm/connect-defense-vm.sh`, then rerun the copy. To check the transfer, compare the commit IDs. Both commands should print the same hash.

```bash
git -C "$checkout" rev-parse HEAD
~/goinfre/iot-desktop-vm/connect-defense-vm.sh 'git -C ~/ckannane-iot rev-parse HEAD'
```

Switch to the Ubuntu terminal, run `cd ~/ckannane-iot`, and start [Part 1](#part-1-k3s-controller-and-worker). The submission checkout keeps its Vogsphere remote inside Ubuntu too.

## Check GitHub access before the defense

Part 3 uses the public [agimi-iot-deploy](https://github.com/ThEWoLf882-42/agimi-iot-deploy) repository. It has `deployment.yaml` and `service.yaml` at the root of `main`. Argo CD reads over HTTPS. For pushes, Ubuntu uses a repo-specific SSH key held on the physical computer. [GitHub deploy keys](https://docs.github.com/en/authentication/connecting-to-github-with-ssh/managing-deploy-keys)

### Use the host key with the prepared VM

Before Part 3, open this connection from the **physical computer**. The launcher starts a temporary SSH agent with only `~/.ssh/agimi-iot-deploy` and makes that agent available to Ubuntu for this session. The private key stays on the physical computer. Use the terminal that opens through this command for version switching. [GitHub SSH agent forwarding](https://docs.github.com/en/authentication/connecting-to-github-with-ssh/using-ssh-agent-forwarding)

```bash
~/goinfre/iot-desktop-vm/connect-defense-vm.sh --github
```

In that **Ubuntu** session, validate the push connection. When the commits match, expect `Everything up-to-date`. If a version commit is waiting after a failed push, the dry run shows the proposed update. Rerun the same `set_version.sh` command to publish the existing commit.

```bash
cd ~/ckannane-iot
git -C ~/agimi-iot-deploy push --dry-run origin HEAD:refs/heads/main
```

### Set up forwarding on another computer

On the **physical computer**, generate a new key for the deployment repo. In that repo's GitHub settings, open **Deploy keys**, add the `.pub` key, and check **Allow write access**.

```bash
ssh-keygen -t ed25519 -f ~/.ssh/agimi-iot-deploy -C 'IoT deployment'
cat ~/.ssh/agimi-iot-deploy.pub
```

From the **physical computer**, open an SSH session with a temporary agent. This example uses the desktop VM. For the headless VM, use its usual SSH command with `-A` added.

```bash
ssh-agent bash -c 'ssh-add "$HOME/.ssh/agimi-iot-deploy" && exec ssh -A -p 22220 vmuser@127.0.0.1'
```

Inside Ubuntu, run `ssh -o HostKeyAlgorithms=ssh-ed25519 -T git@github.com` once and compare the host fingerprint to GitHub's published value before accepting it. GitHub should report successful authentication and say it provides no shell access. [GitHub SSH fingerprints](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/githubs-ssh-key-fingerprints)

Clone the deployment repository once **inside Ubuntu** and set its push URL to SSH. Set your commit identity there if it is missing. This configuration belongs to the deployment checkout.

```bash
git clone --branch main https://github.com/ThEWoLf882-42/agimi-iot-deploy.git ~/agimi-iot-deploy
git -C ~/agimi-iot-deploy remote set-url --push origin git@github.com:ThEWoLf882-42/agimi-iot-deploy.git
git -C ~/agimi-iot-deploy config core.sshCommand 'ssh -o BatchMode=yes -o StrictHostKeyChecking=yes'
git -C ~/agimi-iot-deploy config user.name 'Your Name'
git -C ~/agimi-iot-deploy config user.email 'your-github-commit-email@example.com'
```

If you need to recreate the deployment repository, start a public repo whose name includes a team member's login. Commit [deployment.yaml](p3/confs/app/deployment.yaml) and [service.yaml](p3/confs/app/service.yaml) at its root on `main`. Update `repoURL` in the [Argo CD Application](p3/confs/argocd-application.yaml). The version script reads that same URL. Use a fresh deployment checkout if you change the URL.

## Defense walkthrough

After copying the evaluator's checkout, use `--provision` to apply its provisioning scripts even when the Rocky guests already exist.

### Part 1. K3s controller and worker

```bash
cd ~/ckannane-iot/p1
vagrant up --provider=virtualbox --provision
vagrant status

vagrant ssh ckannaneS -c '
  set -e
  hostname
  ip -br -4 addr
  timeout 180 bash -c "until kubectl get --raw=/readyz --request-timeout=5s >/dev/null 2>&1; do sleep 3; done"
  kubectl wait --for=condition=Ready node/ckannanes node/ckannanesw --timeout=180s
  kubectl get nodes -o wide
'
vagrant ssh ckannaneSW -c 'hostname; ip -br -4 addr; systemctl is-active k3s-agent'
```

**Expected output.** Vagrant lists two running guests. Both SSH commands connect without a guest password. The node table includes these values.

```text
NAME         STATUS   ROLES           INTERNAL-IP
ckannanes    Ready    control-plane   192.168.56.110
ckannanesw   Ready    <none>          192.168.56.111
```

The worker command ends with `active`. Each address should appear on the corresponding guest's private interface.

**Explain in the defense.** The [Vagrantfile](p1/Vagrantfile) uses an official Rocky Linux box and gives each guest a fixed private IP. The controller runs the Kubernetes API. The worker runs `k3s-agent` and joins the controller with the shared K3s token. `kubectl get nodes -o wide` shows that both nodes joined with the expected IPs. The controller uses 1.5 GiB because it stalled at the subject's recommended 1 GiB in the test VM. The worker uses 1 GiB and each guest has one vCPU.

### Part 2. Traefik routing

Halt Part 1 first. Part 2 reuses the controller's address, `192.168.56.110`.

```bash
cd ~/ckannane-iot/p1
vagrant halt
cd ../p2
vagrant up --provider=virtualbox --provision

vagrant ssh agimiS -c '
  set -e
  timeout 240 bash -c "until kubectl get --raw=/readyz --request-timeout=5s >/dev/null 2>&1; do sleep 3; done"
  kubectl -n kube-system wait --for=create deployment/traefik --timeout=180s
  kubectl -n kube-system rollout status deployment/traefik --timeout=300s
  kubectl wait --for=create deployment/app-one deployment/app-two deployment/app-three --timeout=180s
  kubectl rollout status deployment/app-one deployment/app-two deployment/app-three --timeout=180s
  kubectl get deployments
  kubectl describe ingress apps-ingress
'
```

**Expected output.** The deployment table shows `1/1`, `3/3`, and `1/1` ready replicas. The Ingress details show the rules for `app1.com`, `app2.com`, and the fallback.

```text
NAME        READY   UP-TO-DATE   AVAILABLE
app-one     1/1     1            1
app-two     3/3     3            3
app-three   1/1     1            1
```

Test the three routes from the Ubuntu terminal.

```bash
curl -fsS -H 'Host: app1.com' http://192.168.56.110/
curl -fsS -H 'Host: app2.com' http://192.168.56.110/
curl -fsS -H 'Host: fallback.invalid' http://192.168.56.110/
```

```text
Hello from app1
Hello from app2
Hello from app3
```

For a browser demo, run `sudoedit /etc/hosts` inside Ubuntu and add this entry. Open `http://app1.com/`, `http://app2.com/`, and `http://192.168.56.110/` in the Ubuntu browser. The IP URL shows app 3 because its Host header matches neither domain. Remove the entry after the demo to restore normal name resolution.

```text
192.168.56.110 app1.com app2.com
```

**Explain in the defense.** A Deployment maintains the application pods. A Service gives those pods a stable endpoint. The [Ingress manifest](p2/confs/ingress.yaml) tells Traefik to choose the Service based on the HTTP `Host` header. The rule without a host matches the fallback request and sends it to app 3. Point out that app 2's Deployment specifies three replicas. This Rocky guest uses two vCPUs and 2 GiB of RAM because K3s timed out during the Ingress rollout with one vCPU in the nested VM.

### Part 3. GitHub and Argo CD

For the CLI version demo, use the [Ubuntu session with the forwarded host key](#use-the-host-key-with-the-prepared-vm).

Halt Part 2 to free its resources. Run the installer to show how the project sets up Docker, k3d, `kubectl`, and the Argo CD CLI. On the prepared VM, it reuses the installed tools.

```bash
cd ~/ckannane-iot/p2
vagrant halt
cd ..
bash p3/scripts/install.sh
```

If the installer adds you to the `docker` group, log out of Ubuntu and back in, or reconnect over SSH. Set `v1` on GitHub and start the cluster.

```bash
cd ~/ckannane-iot
docker info --format '{{.ServerVersion}}'
bash p3/scripts/set_version.sh v1
bash p3/scripts/bootstrap.sh

kubectl config use-context k3d-iot-cluster
kubectl get namespaces argocd dev
kubectl -n dev get pods
kubectl -n argocd get application wil-playground
curl -fsS http://localhost:8888/
```

**Expected output.** Docker prints a server version. Both namespaces are `Active`, the playground pod is `1/1 Running`, and the application reports `Synced` and `Healthy`. The HTTP response shows `v1`.

```text
NAME     STATUS
argocd   Active
dev      Active

NAME             SYNC STATUS   HEALTH STATUS
wil-playground   Synced        Healthy

{"status":"ok", "message": "v1"}
```

Push `v2` to the deployment repository. The refresh asks Argo CD to check Git immediately. The wait checks the revision against the commit just pushed from that separate checkout.

You can also edit `deployment.yaml` on GitHub from the Ubuntu browser. Change the image tag to `v2`, commit to `main`, then run the same block. The version script pulls the published commit so the revision check uses the right hash.

```bash
bash p3/scripts/set_version.sh v2
deploy_checkout="${IOT_APP_WORKDIR:-$HOME/agimi-iot-deploy}"
git -C "$deploy_checkout" log -1 --oneline

kubectl -n argocd annotate application/wil-playground \
  argocd.argoproj.io/refresh=normal --overwrite
kubectl -n argocd wait application/wil-playground \
  --for=jsonpath='{.status.sync.revision}'="$(git -C "$deploy_checkout" rev-parse HEAD)" \
  --timeout=300s
kubectl -n argocd wait application/wil-playground \
  --for=jsonpath='{.status.sync.status}'=Synced --timeout=300s
kubectl -n dev rollout status deployment/wil-playground --timeout=300s
kubectl -n argocd get application wil-playground
kubectl -n argocd get application wil-playground -o jsonpath='{.status.sync.revision}{"\n"}'
curl -fsS http://localhost:8888/
```

```text
application.argoproj.io/wil-playground condition met
deployment "wil-playground" successfully rolled out
{"status":"ok", "message": "v2"}
```

**Explain in the defense.** K3s is the Kubernetes distribution. k3d runs K3s nodes as Docker containers. The [Argo CD Application](p3/confs/argocd-application.yaml) watches the root of `main` in the deployment repository and deploys into `dev`. The version script commits a change from `wil42/playground:v1` to `wil42/playground:v2` in that repository. Show the Git commit, the synced revision, and the changed HTTP response as proof.

#### Open the Argo CD UI

Argo CD generates an initial password for `admin`. Retrieve it privately inside Ubuntu.

```bash
argocd admin initial-password --context k3d-iot-cluster -n argocd
```

On the prepared VM, open [Argo CD in the physical browser](https://127.0.0.1:18080/). To use the Ubuntu browser, leave this port forward running in a second Ubuntu terminal.

```bash
kubectl --context k3d-iot-cluster -n argocd port-forward svc/argocd-server 8080:443
```

Open [Argo CD](https://localhost:8080) in the Ubuntu VM's browser and sign in as `admin`. Show the Git source, sync status, and resources in `dev`. If you built the headless VM, use [the SSH tunnel](#open-argo-cd-from-the-physical-browser) to reach the UI from your physical computer.

### Bonus. Local GitLab

Keep the Part 3 cluster running. On the prepared VM, GitLab's web and background worker deployments are paused until this demo. The setup script starts them after it checks the database migrations. Run the bonus setup from the project root inside Ubuntu.

```bash
cd ~/ckannane-iot
bash bonus/scripts/setup.sh

kubectl -n gitlab get jobs,pods
kubectl -n argocd get application wil-playground \
  -o jsonpath='{.spec.source.repoURL}{"\n"}'
curl -fsS http://localhost:8888/
```

**Expected output.** The GitLab migration job is complete, the web service is running, and the Argo CD source points to the GitLab service inside the cluster. A fresh bonus repository starts at `v1`.

```text
http://gitlab-webservice-default.gitlab.svc:8181/root/ckannane-iot.git
{"status":"ok", "message": "v1"}
```

Open [GitLab in the physical browser](http://127.0.0.1:18081/) with the prepared VM, or open [local GitLab](http://gitlab.k3d.local) in Ubuntu's browser. Show the `root/ckannane-iot` project. GitLab generates an initial password for `root`. Retrieve it in a private Ubuntu terminal.

```bash
kubectl --context k3d-iot-cluster -n gitlab get secret gitlab-gitlab-initial-root-password \
  -o jsonpath='{.data.password}' | base64 -d
printf '\n'
```

On the SSH path, you can also prove that GitLab serves requests by running this inside Ubuntu and showing `GitLab sign-in HTTP 200`.

```bash
curl -fsS -o /dev/null -w 'GitLab sign-in HTTP %{http_code}\n' \
  http://gitlab.k3d.local/users/sign_in
```

If the local GitLab project is already on `v2`, run `bash bonus/scripts/set_version.sh v1` and wait until the endpoint returns `v1`. Then push `v2` and verify what Argo CD deploys.

```bash
bash bonus/scripts/set_version.sh v2

kubectl -n argocd annotate application/wil-playground \
  argocd.argoproj.io/refresh=normal --overwrite
kubectl -n argocd wait application/wil-playground \
  --for=jsonpath='{.status.sync.revision}'="$(git -C "$HOME/ckannane-iot-gitlab" rev-parse HEAD)" \
  --timeout=300s
kubectl -n argocd wait application/wil-playground \
  --for=jsonpath='{.status.sync.status}'=Synced --timeout=300s
kubectl -n dev rollout status deployment/wil-playground --timeout=300s
curl -fsS http://localhost:8888/
```

```text
{"status":"ok", "message": "v2"}
```

**Explain in the defense.** The bonus installs GitLab in the `gitlab` namespace. The [bonus Application](bonus/confs/argocd-application.yaml) switches the same Argo CD application to the local GitLab repository. The deployment still goes to `dev` and uses the same port. The new version comes from a GitLab commit.

## Rehearsal results

| Part | Verified on the prepared VM |
| --- | --- |
| 1 | Both nodes reached `Ready` at the expected private IPs, and `k3s-agent` was active. |
| 2 | All three Host-header requests passed. App 2 had `3/3` ready replicas. |
| 3 | Argo CD deployed `v1`, `v2`, and `v1` from the dedicated GitHub repository. The push script passed the same sequence against a local test remote. |
| Bonus | GitLab returned HTTP `200`, and Argo CD deployed `v1`, `v2`, and `v1` from local pushes. Rerunning setup brought the paused GitLab workloads back up. |

For GitLab's first installation on the 5 GiB VM, the web and background workers were paused during database migrations. If migrations stall on a new VM, check the jobs with `kubectl -n gitlab get jobs,pods` and read their logs with `kubectl -n gitlab logs -l app=migrations --tail=80`.

## Shut down the host VM

After the defense, halt any running Rocky guests with `vagrant halt` from their `p1` or `p2` directory. If the Part 3 cluster is running, stop it with `k3d cluster stop iot-cluster`. Then shut down Ubuntu from its own terminal.

```bash
sudo poweroff
```

Use the same QEMU startup command or VirtualBox **Start** button to reuse the VM on the next run.

## Build a fresh Ubuntu VM

Use this setup if you need a new Ubuntu host VM. Both paths use Ubuntu 24.04 LTS amd64, nested virtualization, NAT, and a 50 GiB virtual disk. The examples use four vCPUs and 5 GiB of RAM for the Ubuntu host. Each Rocky guest gets its own resources from its Vagrantfile.

### Headless Ubuntu with QEMU/KVM

Boot a preinstalled Ubuntu image and configure key-based SSH with cloud-init. Run these steps on the **physical Ubuntu computer**. [Ubuntu QEMU setup](https://ubuntu.com/os/docs/latest/how-to/virtualization/virtual-machines/qemu/), [Ubuntu cloud-init setup](https://ubuntu.com/docs/public-images/public-images-how-to/use-local-cloud-init-ds/)

#### Enable KVM on the physical computer

If the physical computer already has QEMU, `qemu-img`, `xorriso`, `curl`, SSH, and `rsync`, start with the hardware checks below.

```bash
sudo apt-get update
sudo apt-get install -y qemu-system-x86 qemu-utils xorriso curl openssh-client rsync
```

```bash
grep -m1 -owE 'vmx|svm' /proc/cpuinfo
if [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
  echo 'KVM is accessible'
fi
for flag in /sys/module/kvm_{intel,amd}/parameters/nested; do
  if [ -r "$flag" ]; then
    cat "$flag"
  fi
done
```

Expect `vmx` on Intel or `svm` on AMD, `KVM is accessible`, and `Y` or `1` for nesting. If the CPU flag is missing, enable VT-x or AMD-V in the physical computer's firmware and reboot. If `/dev/kvm` belongs to group `kvm` and your account lacks access, have an administrator add you to that group, then log out and back in. [Ubuntu nested virtualization guide](https://ubuntu.com/os/docs/latest/how-to/virtualization/virtual-machines/enable-nested-virtualization/)

#### Create the cloud VM disk and SSH key

The default storage directory is `$HOME/iot-cloud-vm`. On a lab computer with limited home storage, set `IOT_CLOUD_DIR` in each **physical** terminal you use for this cloud VM.

```bash
export IOT_CLOUD_DIR="/goinfre/$(id -un)/iot-cloud-vm"
```

Run this once to verify the image, create the virtual disk, and configure the SSH key. Reruns reuse the disk and key. [Ubuntu Minimal 24.04 images](https://cloud-images.ubuntu.com/minimal/releases/noble/release/)

```bash
(
  set -euo pipefail
  vm_dir="${IOT_CLOUD_DIR:-$HOME/iot-cloud-vm}"
  mkdir -p -m 700 "$vm_dir"
  cd "$vm_dir"

  if [ ! -e ubuntu.qcow2 ]; then
    image=ubuntu-24.04-minimal-cloudimg-amd64.img
    image_url=https://cloud-images.ubuntu.com/minimal/releases/noble/release
    curl -fsSL --retry 3 -O "$image_url/$image"
    curl -fsSL --retry 3 -O "$image_url/SHA256SUMS"
    awk -v image="$image" '$2 == image || $2 == "*" image' SHA256SUMS | sha256sum --check
    qemu-img convert -f qcow2 -O qcow2 "$image" ubuntu.qcow2.new
    qemu-img resize ubuntu.qcow2.new 50G
    mv ubuntu.qcow2.new ubuntu.qcow2
  fi

  if [ ! -e ssh-key ]; then
    ssh-keygen -q -t ed25519 -N '' -f ssh-key
  fi

  cat > user-data <<EOF
#cloud-config
ssh_pwauth: false
ssh_authorized_keys:
  - $(cat ssh-key.pub)
EOF

  cat > meta-data <<'EOF'
instance-id: iot-host-01
local-hostname: iot-host
EOF

  xorriso -as mkisofs -quiet -o seed.iso -V CIDATA -J -r user-data meta-data
)
```

The image check should print `ubuntu-24.04-minimal-cloudimg-amd64.img: OK`. Keep `ssh-key` on your physical computer. The seed image only contains its public key.

#### Boot the cloud VM and log in

Start the VM from the physical computer and leave this terminal open. Use the same command for later boots. `-cpu host` exposes virtualization features to Ubuntu, and QEMU forwards SSH on `127.0.0.1:22220`. [QEMU command-line reference](https://www.qemu.org/docs/master/system/invocation.html)

```bash
vm_dir="${IOT_CLOUD_DIR:-$HOME/iot-cloud-vm}"
qemu-system-x86_64 \
  -name iot-host -machine q35,accel=kvm -cpu host -smp 4 -m 5120 \
  -drive "file=$vm_dir/ubuntu.qcow2,if=virtio,format=qcow2" \
  -drive "file=$vm_dir/seed.iso,if=virtio,format=raw,readonly=on" \
  -netdev user,id=net0,hostfwd=tcp:127.0.0.1:22220-:22 \
  -device virtio-net-pci,netdev=net0 -nographic
```

Once Ubuntu shows a login prompt, connect from a second **physical** terminal. Use the same `IOT_CLOUD_DIR` if you set it above.

```bash
vm_dir="${IOT_CLOUD_DIR:-$HOME/iot-cloud-vm}"
ssh -i "$vm_dir/ssh-key" -o IdentitiesOnly=yes -p 22220 ubuntu@127.0.0.1
```

The prompt should change to `ubuntu@iot-host:~$`. You are now **inside the Ubuntu host VM**. Run these checks here.

```bash
cloud-init status --wait
hostname
systemd-detect-virt --vm
uname -m
grep -m1 -owE 'vmx|svm' /proc/cpuinfo
lsblk -dn -o NAME,SIZE,TYPE /dev/vda
```

```text
status: done
iot-host
kvm
x86_64
vmx
vda   50G disk
```

AMD CPUs show `svm` in place of `vmx`. Continue at [Get the project into Ubuntu](#get-the-project-into-ubuntu).

#### Open Argo CD from the physical browser

For the headless cloud VM, leave the Argo CD port forward running inside Ubuntu as described in the [Part 3 UI steps](#open-the-argo-cd-ui). Then run this in a physical terminal.

```bash
vm_dir="${IOT_CLOUD_DIR:-$HOME/iot-cloud-vm}"
ssh -i "$vm_dir/ssh-key" -o IdentitiesOnly=yes -p 22220 -N \
  -L 18080:127.0.0.1:8080 -L 18888:127.0.0.1:8888 ubuntu@127.0.0.1
```

While the tunnel runs, open [Argo CD](https://localhost:18080) or the [playground app](http://localhost:18888/) on the physical computer.

### Ubuntu Desktop with VirtualBox

#### Create the desktop VM automatically

On your **physical x86-64 Linux computer** with VirtualBox 7.2 installed, open a terminal in the project checkout and run the [VM creation script](p1/scripts/create_ubuntu_vm.sh).

```bash
bash p1/scripts/create_ubuntu_vm.sh && VBoxManage startvm "iot-host" --type gui
```

The script checks disk space, downloads and verifies the Ubuntu Desktop ISO, and attaches it to `iot-host`. It stores VM files in `~/iot-desktop-vm` or in `/goinfre/<your-user>/iot-desktop-vm` when that lab directory is writable. [Ubuntu 24.04 ISO downloads](https://releases.ubuntu.com/24.04/), [VirtualBox command reference](https://docs.oracle.com/en/virtualization/virtualbox/7.2/user/vboxmanage.html)

Expect a `Verified` line followed by confirmation that `iot-host` was created. The installer opens after setup succeeds. Continue at [Install Ubuntu and open its terminal](#install-ubuntu-and-open-its-terminal). To choose a different storage directory, set `IOT_VM_DIR=/path/to/your/vm-directory` before running the script.

#### Resume a download after running out of space

If `curl` reports `Failure writing output to destination`, check the free space with `df -h`. On the lab computers, you can move the `.iso.part` file from the old home directory to `/goinfre` and continue from the same byte position.

```bash
vm_dir="/goinfre/$(id -un)/iot-desktop-vm"
mkdir -p "$vm_dir"
for partial in "$HOME"/iot-desktop-vm/*.iso.part; do
  if [ -f "$partial" ]; then
    mv -n -- "$partial" "$vm_dir/"
  fi
done
IOT_VM_DIR="$vm_dir" bash p1/scripts/create_ubuntu_vm.sh && VBoxManage startvm "iot-host" --type gui
```

If VirtualBox reports `NS_ERROR_SOCKET_FAIL`, check `VBoxManage list vms` in your physical desktop terminal. A successful command may print an empty list if this is your first VM. On Linux, VirtualBox uses a local socket to communicate with `VBoxSVC`. [Oracle's Linux host troubleshooting](https://docs.oracle.com/en/virtualization/virtualbox/7.2/user/Troubleshooting.html)

#### Boot the downloaded Desktop ISO with QEMU/KVM

Use QEMU/KVM if VirtualBox fails at startup. On the **physical computer**, check [KVM access](#enable-kvm-on-the-physical-computer) and run `sudo apt-get install -y qemu-system-gui`. If the creation script stopped before downloading the ISO, download the Desktop AMD64 ISO and its `SHA256SUMS` file from the Ubuntu release page. In the download directory, verify the ISO with `sha256sum --ignore-missing -c SHA256SUMS` and look for `OK` next to the Desktop ISO's filename. [Ubuntu 24.04 ISO downloads](https://releases.ubuntu.com/24.04/)

Set `vm_dir` to the directory containing that ISO or the ISO verified by the creation script.

```bash
(
  set -e
  vm_dir="/goinfre/$(id -un)/iot-desktop-vm"
  iso=$(find "$vm_dir" -maxdepth 1 -type f -name 'ubuntu-24.04*-desktop-amd64.iso' | sort -V | tail -n 1)
  test -n "$iso"
  if [[ ! -e "$vm_dir/ubuntu-desktop.qcow2" ]]; then
    qemu-img create -f qcow2 "$vm_dir/ubuntu-desktop.qcow2" 50G
  fi

  qemu-system-x86_64 \
    -name iot-host-desktop -machine q35,accel=kvm -cpu host -smp 4 -m 5120 \
    -drive "file=$vm_dir/ubuntu-desktop.qcow2,if=virtio,format=qcow2" \
    -cdrom "$iso" -boot once=d \
    -netdev user,id=net0,hostfwd=tcp:127.0.0.1:22220-:22 \
    -device virtio-net-pci,netdev=net0 -display gtk
)
```

Continue at [Install Ubuntu and open its terminal](#install-ubuntu-and-open-its-terminal). For later boots, omit the `-cdrom` and `-boot once=d` arguments and reuse `ubuntu-desktop.qcow2`.

#### Create the same VM in VirtualBox Manager

1. Install VirtualBox on your physical computer and download the **Ubuntu Desktop 24.04 LTS 64-bit PC (AMD64)** ISO. In VirtualBox Manager, click **New**, name the VM `iot-host`, and select the ISO. Use **Linux / Ubuntu (64-bit)** if VirtualBox asks for the OS type, and disable unattended installation to use the Ubuntu installer. [VirtualBox installation](https://docs.oracle.com/en/virtualization/virtualbox/7.2/user/installation.html), [VirtualBox VM creation guide](https://docs.oracle.com/en/virtualization/virtualbox/7.2/user/create-vm.html), [Ubuntu 24.04 ISO downloads](https://releases.ubuntu.com/24.04/)
2. Set **Base Memory** to `5120 MB`, **Processors** to `4`, and create a new dynamically allocated **50 GB** virtual disk. Leave **Adapter 1** attached to **NAT** for internet access.
3. With the VM powered off, open **Settings → System → Processor**, enable **Nested VT-x/AMD-V**, and save. You can also run `VBoxManage modifyvm "iot-host" --nested-hw-virt=on` on the physical computer. [VirtualBox nested virtualization](https://docs.oracle.com/en/virtualization/virtualbox/7.2/user/AdvancedTopics.html)
4. Select `iot-host` and click **Start**. Complete the Ubuntu installation below. On defense day, start `iot-host` again from VirtualBox Manager.

#### Install Ubuntu and open its terminal

1. In the VM window, select **Try or Install Ubuntu**, then **Install Ubuntu**. Use the VM's new virtual disk as the installation target. The guided **Erase disk and install Ubuntu** option formats that virtual disk. [Ubuntu installation guide](https://ubuntu.com/desktop/docs/en/24.04/tutorial/install-ubuntu-desktop/)
2. When prompted, set the computer name to `iot-host` and create a user such as `vmuser`. Remember its password for `sudo`. Finish installation, eject the ISO from the virtual optical drive when prompted, and restart from the virtual disk.
3. Sign in to Ubuntu **inside the VM window**. Open **Terminal** from Ubuntu's applications menu and use it for the project commands.

Check the installed environment from the Ubuntu terminal.

```bash
hostname
systemd-detect-virt --vm
uname -m
grep -m1 -owE 'vmx|svm' /proc/cpuinfo
```

Expected output resembles the following on an Intel host using VirtualBox. AMD CPUs expose `svm`.

```text
iot-host
oracle
x86_64
vmx
```

If the last command prints nothing, power off Ubuntu and check that the outer hypervisor exposes VT-x or AMD-V to the guest before installing VirtualBox inside it.

#### Optional SSH for the desktop VM

To connect from the physical computer, first install and start SSH **inside Ubuntu**.

```bash
sudo apt-get update
sudo apt-get install -y openssh-server rsync
sudo systemctl enable --now ssh
hostname -I
```

The desktop QEMU command already forwards port `22220`. For VirtualBox, shut down the Ubuntu VM, run this on the **physical computer**, and start the VM again. [VirtualBox NAT port forwarding](https://docs.oracle.com/en/virtualization/virtualbox/7.2/user/networkingdetails.html)

```bash
VBoxManage modifyvm "iot-host" --nat-pf1='iot-ssh,tcp,127.0.0.1,22220,,22'
```

Connect from the physical terminal. Replace `vmuser` if you chose a different Ubuntu username.

```bash
ssh -p 22220 vmuser@127.0.0.1
```

After login, `hostname` should print `iot-host`. If the physical computer can reach the guest directly, `ssh vmuser@VM_IP` also works with the guest IP from `hostname -I`.

### Get the project into Ubuntu

Clone from Vogsphere on the **physical computer** as in the [evaluation workflow](#copy-the-vogsphere-checkout-into-the-prepared-vm). Open a physical terminal in that checkout. Include `.git` so the evaluator can verify the submitted commit inside Ubuntu. Install `rsync` **inside Ubuntu** with `sudo apt-get update && sudo apt-get install -y rsync` before copying.

For the headless QEMU VM, use the same `IOT_CLOUD_DIR` and SSH key as during setup.

```bash
vm_dir="${IOT_CLOUD_DIR:-$HOME/iot-cloud-vm}"
rsync -a --exclude='.vagrant/' --exclude='.k3s-token' \
  -e "ssh -i '$vm_dir/ssh-key' -o IdentitiesOnly=yes -p 22220" \
  ./ ubuntu@127.0.0.1:ckannane-iot/
```

For the desktop VM, follow [Optional SSH](#optional-ssh-for-the-desktop-vm) and replace `vmuser` with your Ubuntu username if needed.

```bash
rsync -a --exclude='.vagrant/' --exclude='.k3s-token' \
  -e 'ssh -p 22220' ./ vmuser@127.0.0.1:ckannane-iot/
```

### Install Vagrant and VirtualBox inside Ubuntu

Run the host setup from the checkout inside Ubuntu.

```bash
cd ~/ckannane-iot
bash p1/scripts/setup_host.sh
```

The script checks nested virtualization, installs VirtualBox and Vagrant, and adds your Ubuntu user to `vboxusers`. If it asks for a reboot, reboot Ubuntu and rerun the script. After installation, log out and back in or reconnect over SSH to pick up group membership, then run these checks.

```bash
VBoxManage --version
vagrant --version
id -nG
```

Expect a VirtualBox version, a Vagrant version, and `vboxusers` in the group list. [Check GitHub access](#check-github-access-before-the-defense), then start at [Part 1](#part-1-k3s-controller-and-worker) and use this Ubuntu VM for every part.
