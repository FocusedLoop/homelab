# docs

How to use and configure what's in this repo. One file per manifest directory.

| Doc | Directory | Namespace |
|---|---|---|
| [bots.md](bots.md) | `k8s/bots/` | `bots` |
| [slop.md](slop.md) | `k8s/slop/` | `slop` |
| [services.md](services.md) | `k8s/services/` | `services` |
| [gpu.md](gpu.md) | `k8s/gpu/` | `kube-system` |

## Scripts

Set up the image registry. Both are idempotent and exit non-zero if their own
check fails.

| Script | Run where | What it does |
|---|---|---|
| `scripts/setup-registry-server.sh` | server, once, no sudo | Starts the `lab-registry` container and checks both endpoints answer |
| `scripts/setup-registry-client.sh` | every worker node, sudo | Points containerd at the registry over HTTP, restarts it, confirms via CRI |

A new worker node needs one command:

```
sudo bash scripts/setup-registry-client.sh
```

Takes an optional `host:port` if the registry moves. It also fixes containerd's
default `config_path`, which containerd can't read. Without the fix, pulls fail
with `http: server gave HTTP response to HTTPS client`.

## Cluster facts you need before deploying anything

| | `joshuaserver` | `compute-pi-1` |
|---|---|---|
| Architecture | amd64 | **arm64** |
| Role | control plane, GPU | worker |
| Taint | none | `role=bots:NoSchedule` |
| Label | `gpu=nvidia` | `role=bots` |

- **No StorageClass.** Use `hostPath`. A `PersistentVolumeClaim` stays
  `Pending` forever.
- **No ingress controller.** Use `kubectl port-forward` or a `NodePort`.
- **CoreDNS only runs on the server.** Pods on the Pi need the server up for
  DNS.

## Deploying to the Pi

Both of these are required. With only the `nodeSelector`, the pod stays
`Pending`:

```yaml
nodeSelector:
  role: bots
tolerations:
  - key: role
    operator: Equal
    value: bots
    effect: NoSchedule
```

Images must be built for arm64:

```
docker buildx build --builder multi --platform linux/arm64 -t localhost:5000/<name>:<tag> --load .
docker push localhost:5000/<name>:<tag>
```

Reference it in the manifest as `192.168.0.194:5000/<name>:<tag>`. Push to
`localhost`, pull from the IP. Both names point to the same image.

Builds run under qemu. Budget ~25 minutes for a Python image with ML
dependencies.

## Adding a namespace

1. `namespace.yaml`
2. `networkpolicy.yaml`, default-deny egress
3. a `CiliumNetworkPolicy` per workload, opening only what it needs
4. the workload

**Apply the network policy before the workload.** Until it's applied, pods in
the namespace have open egress.

## Every egress policy needs DNS first

Under default-deny a pod can't resolve names. `toFQDNs` rules also need this
rule: Cilium gets the allowed IPs from the pod's DNS lookups.

```yaml
egress:
  - toEndpoints:
      - matchLabels:
          k8s:io.kubernetes.pod.namespace: kube-system
          k8s-app: kube-dns
    toPorts:
      - ports: [{port: "53", protocol: ANY}]
        rules:
          dns:
            - matchPattern: "*"
```

Then add `toFQDNs` entries for the hosts the workload needs.

Set `ndots: "1"` so external names resolve in one query:

```yaml
dnsConfig:
  options:
    - name: ndots
      value: "1"
```

## Checking what's deployed

```
kubectl -n <ns> get all,netpol,cnp,secrets
hubble observe -n <ns> --verdict DROPPED --last 50
```

`get all` omits NetworkPolicies, CiliumNetworkPolicies, Secrets and ConfigMaps,
so name them explicitly.

`hubble observe --verdict DROPPED` shows the destinations a workload was blocked
from reaching.

## Conventions

- Manifests carry no comments; explanation goes in these docs.
- Destructive steps are marked **DESTRUCTIVE**.
- Secrets are never committed. They're created from each project's `.env`.
- Personal notes and session logs live in `notes/`, gitignored.
