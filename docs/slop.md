# k8s/slop

Namespace for AI-generated and throwaway workloads, kept apart from
[`k8s/bots/`](bots.md) so there's a clear line between what was built and what
was slopped together.

Nothing here is trusted or maintained.

## Rules

- Default-deny egress. Every workload needs an explicit Cilium policy or it
  reaches nothing.
- No secrets in git. Created by hand from the project's own `.env`.
- Sandbox credentials only. Nothing in `slop` gets keys that can move money or
  write to anything real.
- Pinned to `compute-pi-1` (`role=bots`), so slop can't eat the server.

## Files

| File | Contains |
|---|---|
| `namespace.yaml` | Namespace `slop` |
| `networkpolicy.yaml` | `default-deny-egress` |
| `cnp-tradingbot.yaml` | Egress allowances for `tradingbot` |
| `deployment.yaml` | Deployment `tradingbot` |

## Install

```
cd k8s/slop
kubectl apply -f namespace.yaml
# create the secret here, see below
kubectl apply -f networkpolicy.yaml
kubectl apply -f cnp-tradingbot.yaml
kubectl apply -f deployment.yaml
kubectl -n slop get pods -o wide -w
```

That order is not optional. The secret is namespaced, so it needs the namespace
first, and the network policy has to precede the Deployment for the reason given
in [index.md](index.md#adding-a-namespace).

## The secret

```
kubectl -n slop create secret generic <name>-keys --from-env-file=<project-dir>/.env
kubectl -n slop describe secret <name>-keys
```

For the trading bot that is `tradingbot-keys`, built from the `.env` in its own
repo. The file never enters this one.

`--from-env-file` skips comments and blank lines, so it picks up exactly the
keys in the file and nothing else. `describe` prints names and byte counts,
never values.

The Deployment reads them with `envFrom`, so adding a key to `.env` and
recreating the secret needs no manifest change.

A Kubernetes Secret is base64, not encryption. Anyone with `get secrets` in
this namespace reads them in clear. That's why the sandbox-credentials-only rule
exists.

## Updating the image

```
cd <project-dir>
docker buildx build --builder multi --platform linux/arm64 -t localhost:5000/<name>:<tag> --load .
docker push localhost:5000/<name>:<tag>
kubectl -n slop rollout restart deploy/<name>
```

Build times and why the push and pull names differ are in
[index.md](index.md#deploying-to-the-pi).

`v1` is a mutable tag reused across builds, so `rollout undo` can't return you
to a previous image. Use a distinct tag per build if you need that.

## State on disk

`tradingbot` keeps its positions in a single file on the Pi
(`/var/lib/tradingbot/data`, mounted as `hostPath`). Two settings exist for that
reason and must not be changed:

```yaml
strategy:
  type: Recreate
replicas: 1
```

The default `RollingUpdate` starts the new pod before stopping the old one. Both
would mount the same path and both would write the state file; whichever saved
last wins and the other's writes are lost, with no error anywhere. `replicas: 1`
for the same reason.

`terminationGracePeriodSeconds: 150` gives the process time to finish its
current poll and save on SIGTERM. The default 30s kill loses everything since
the last save.

Host directories must be owned by the container's uid:

```
sudo mkdir -p /var/lib/tradingbot/data/state /var/lib/tradingbot/data/news /var/lib/tradingbot/logs
sudo chown -R 10001:10001 /var/lib/tradingbot
```

Because this is a `hostPath`, the pod is pinned to that node.

## Egress

`cnp-tradingbot.yaml` allows DNS to CoreDNS plus five hosts:
`query1.finance.yahoo.com`, `query2.finance.yahoo.com`, `fc.yahoo.com`,
`finnhub.io`, `data.alpaca.markets`.

Reddit is deliberately excluded. Its RSS returns 404 and produced most of the
bot's log noise while contributing nothing.

The registry needs **no** entry here. Image pulls are done by the kubelet on the
host, not by the pod, so they don't traverse this policy.

## Operating

```
kubectl -n slop get all,netpol,cnp,secrets
kubectl -n slop logs deploy/tradingbot -c tradingbot -f
kubectl -n slop rollout status deploy/tradingbot
hubble observe -n slop --verdict DROPPED --last 50
```

The container is named `tradingbot`, so `-c tradingbot` for `logs`, and
`kubectl -n slop set image deploy/tradingbot tradingbot=<image>`.

## Troubleshooting

| Symptom | Cause |
|---|---|
| Pod `Pending` | Missing the `role=bots` toleration, or the Pi is NotReady |
| `CreateContainerConfigError` | Secret `tradingbot-keys` doesn't exist |
| Starts but every feed is empty | A host is missing from `cnp-tradingbot.yaml`. Check `hubble observe --verdict DROPPED` |
| `exec format error` | Image built for amd64 |
| State resets to a fresh session | `hostPath` empty or wrongly owned; check `ls -ln /var/lib/tradingbot/data/state` on the Pi |

Images come from the lab registry on the server (`192.168.0.194:5000`). Setup
notes are in `notes/09-registry.md`, local-only.
