# docs

How to use and configure what's in this repo. One file per manifest directory.

| Doc | Directory | Namespace |
|---|---|---|
| [bots.md](bots.md) | `k8s/bots/` | `bots` |
| [slop.md](slop.md) | `k8s/slop/` | `slop` |
| [services.md](services.md) | `k8s/services/` | `services` |
| [gpu.md](gpu.md) | `k8s/gpu/` | `kube-system` |

## Scripts

Setting up the image registry, so it doesn't have to be done by hand again.
Both are idempotent and verify themselves, failing non-zero if they can't.

| Script | Run where | What it does |
|---|---|---|
| `scripts/setup-registry-server.sh` | server, once, no sudo | Starts the `lab-registry` container and checks both endpoints answer |
| `scripts/setup-registry-client.sh` | every worker node, sudo | Points containerd at the registry over HTTP, restarts it, confirms via CRI |

A new worker node needs one command:

```
sudo bash scripts/setup-registry-client.sh
```

Takes an optional `host:port` if the registry ever moves. The client script
exists mainly because containerd ships `config_path` as a colon-separated pair
of directories, reads it as one literal path that doesn't exist, and so ignores
the registry config entirely and falls back to HTTPS. The error it produces
(`http: server gave HTTP response to HTTPS client`) points at TLS rather than at
the real cause.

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
- **CoreDNS only runs on the server.** It doesn't tolerate `role=bots`, so pods
  on the Pi need the server up for DNS.

## Deploying to the Pi

Both of these are required. With only the `nodeSelector`, the pod stays
`Pending` and the reason isn't obvious:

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

Reference it in the manifest as `192.168.0.194:5000/<name>:<tag>`. Push uses
`localhost`, pull uses the IP. Docker only allows plain HTTP to `localhost`,
and the registry stores by repository name, so both are the same image.

Builds run under qemu. Budget ~25 minutes for a Python image with ML
dependencies.

## Adding a namespace

1. `namespace.yaml`
2. `networkpolicy.yaml`, default-deny egress
3. a `CiliumNetworkPolicy` per workload, opening only what it needs
4. the workload

**Apply the network policy before the workload.** A new namespace has no
default-deny, so the reverse order leaves the pod with open egress until the
policy lands.

## Every egress policy needs DNS first

Under default-deny a pod can't resolve names, and the failure looks like a dead
network rather than a policy decision. Cilium enforces `toFQDNs` through its DNS
proxy, so if lookups don't reach CoreDNS the FQDN rules never learn which IPs to
allow:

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

Set `ndots: "1"` as well, or every external lookup makes five failed queries
first:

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

`get all` omits NetworkPolicies, CiliumNetworkPolicies, Secrets and ConfigMaps.
Name them explicitly.

When a workload can't reach something, `hubble observe --verdict DROPPED` names
the destination it wanted, which is usually a missing `matchName`.

## Conventions

- Manifests carry no comments; explanation goes in these docs.
- Destructive steps are marked **DESTRUCTIVE** with the reason they're safe, or
  the reason they aren't.
- Secrets are never committed. They're created from each project's `.env`.
- Personal notes and session logs live in `notes/`, gitignored.
