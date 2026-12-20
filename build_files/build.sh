#!/bin/bash

set -ouex pipefail

# Kubernetes minor version, e.g. 1.37. Fedora ships one package set per minor
# (kubernetes1.37, cri-o1.37, ...), so z-stream updates arrive with image rebuilds
# while the minor version stays pinned until this value is bumped.
KUBERNETES_VERSION="${KUBERNETES_VERSION:?KUBERNETES_VERSION must be set}"

### Install packages

dnf5 install -y --setopt=install_weak_deps=False \
    "kubernetes${KUBERNETES_VERSION}" \
    "kubernetes${KUBERNETES_VERSION}-kubeadm" \
    "kubernetes${KUBERNETES_VERSION}-client" \
    "cri-o${KUBERNETES_VERSION}" \
    "cri-tools${KUBERNETES_VERSION}" \
    containernetworking-plugins \
    helm \
    conntrack-tools \
    ipset \
    ipvsadm

### Remove packages

# Zincati is FCOS's auto-update agent: it follows the upstream FCOS update graph
# (not this image) and reboots nodes on its own schedule, which would drain
# Kubernetes / Ceph nodes without coordination. Updates to this image are
# applied with `bootc upgrade` instead.
dnf5 remove -y zincati

### Configuration

# Copy the contents of system_files/ of the git repo to /. Done after the package
# install so our files win over the packaged %config defaults.
cp -avf "/ctx/system_files"/. /

# CRI-O ships default bridge and loopback CNI configs. Remove them all so pods stay
# pending until the cluster CNI (Cilium, Calico, Flannel, ...) writes its own config.
# With the loopback one present, CRI-O reports the network ready: the node goes Ready
# early and pods created before the real CNI get only a loopback interface, forever.
rm -f /etc/cni/net.d/100-crio-bridge.conflist \
      /etc/cni/net.d/110-crio-ipv4-bridge.conflist.disabled \
      /etc/cni/net.d/200-loopback.conflist

# kubelet's default FlexVolume dir, and the hostPath (DirectoryOrCreate) that
# kubeadm gives kube-controller-manager, both live under /usr, which is read-only
# at runtime. Create the directory in the image so neither one fails.
mkdir -p /usr/libexec/kubernetes/kubelet-plugins/volume/exec

### Services

systemctl enable crio.service
# kubelet restarts in a loop until `kubeadm init` / `kubeadm join` runs; that is expected.
systemctl enable kubelet.service

### Cleanup

dnf5 clean all
rm -rf /var/lib/dnf /run/dnf
