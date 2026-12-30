# homelab

A two-node Kubernetes cluster built by hand with `kubeadm`, plus the manifests
that run on it.

| | |
|---|---|
| Nodes | `joshuaserver` (amd64, RTX 3090) and `compute-pi-1` (Raspberry Pi 4, arm64) |
| Kubernetes | v1.36.5 (kubeadm) |
| CNI | Cilium v1.20.2, replacing kube-proxy, Hubble enabled |
| Pod / service CIDR | `10.244.0.0/16` / `10.96.0.0/12` |
| Image delivery | local registry on the server |

## Docs

Manifests live in `k8s/`, one directory per namespace, and node setup scripts
in `scripts/`. [`docs/`](docs/index.md) explains each of them.

**Read [docs/index.md](docs/index.md) before deploying anything.** It covers the
node constraints, the egress model and the deploy order.
