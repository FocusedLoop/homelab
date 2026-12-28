# homelab

A two-node Kubernetes cluster built by hand with `kubeadm`, plus the manifests
that run on it.

Not a product, not a template. It's a learning lab: everything here was set up
deliberately so I'd understand what each piece does, which means some of it is
done the hard way on purpose.

| | |
|---|---|
| Nodes | `joshuaserver` (amd64, RTX 3090) and `compute-pi-1` (Raspberry Pi 4, arm64) |
| Kubernetes | v1.36.5 (kubeadm, held back for CNI compatibility) |
| CNI | Cilium v1.20.2, replacing kube-proxy, Hubble enabled |
| Pod / service CIDR | `10.244.0.0/16` / `10.96.0.0/12` |
| Image delivery | local registry on the server |

## Where things are

| Path | What's in it |
|---|---|
| [`docs/`](docs/index.md) | How to use and configure everything below |
| [`k8s/bots/`](k8s/bots/) | Long-running bots I built |
| [`k8s/slop/`](k8s/slop/) | AI-generated and throwaway workloads, kept separate |
| [`k8s/gpu/`](k8s/gpu/) | Making the 3090 schedulable |
| [`scripts/`](scripts/) | Setup scripts for a new node |

**Read [docs/index.md](docs/index.md) before deploying anything.** It covers the
node constraints, the egress model, and the ordering rules that will otherwise
cost you an afternoon.

## Not in this repo

Personal working notes, the per-session log and the build-out runbooks are kept
locally and gitignored. They carry host addresses, timings and half-finished
reasoning that isn't useful to anyone else.
