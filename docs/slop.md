# k8s/slop

Namespace for AI-generated and throwaway workloads. Bots I built go in
[`k8s/bots/`](bots.md).

## Rules

- Default-deny egress. Every workload needs an explicit Cilium policy or it
  reaches nothing.
- No secrets in git. Created by hand from the project's own `.env`.
- Sandbox credentials only. Nothing in `slop` gets keys that can move money or
  write to anything real.
- Pinned to `compute-pi-1` (`role=bots`).

## Files

This directory holds only what the namespace owns. Each workload keeps its own
CNP and Deployment in its repo's `k8s/` folder.

| File | Contains |
|---|---|
| `namespace.yaml` | Namespace `slop` |
| `networkpolicy.yaml` | `default-deny-egress` |

## Install

```
cd k8s/slop
kubectl apply -f namespace.yaml
kubectl apply -f networkpolicy.yaml
```

## Adding a workload

1. Build for arm64 and push to the registry.
2. Create its secret, see below.
3. Apply its `CiliumNetworkPolicy`.
4. Apply its Deployment.

```
kubectl apply -f <project-dir>/k8s/cnp.yaml
kubectl apply -f <project-dir>/k8s/deployment.yaml
kubectl -n slop get pods -o wide -w
```

## The secret

```
kubectl -n slop create secret generic <name>-keys --from-env-file=<project-dir>/.env
kubectl -n slop describe secret <name>-keys
```

Built from the `.env` in the workload's own repo.

`--from-env-file` reads each `KEY=value` line and skips comments and blanks.
`describe` prints names and byte counts, not values.

The Deployment reads the keys with `envFrom`. To add a key, add it to `.env` and
recreate the secret.

A Kubernetes Secret is base64, not encryption. Anyone with `get secrets` in
this namespace can read them.

## Updating the image

```
cd <project-dir>
docker buildx build --builder multi --platform linux/arm64 -t localhost:5000/<name>:<tag> --load .
docker push localhost:5000/<name>:<tag>
kubectl -n slop rollout restart deploy/<name>
```

Build times and image names: [index.md](index.md#deploying-to-the-pi).

`v1` is reused across builds, so `rollout undo` returns to the same tag, not the
previous image. Use a new tag per build to keep old images.

## State on disk

For a workload that keeps state in `/var/lib/<name>/data` on the Pi, mounted as
`hostPath`, set in the Deployment:

| Setting | Effect |
|---|---|
| `strategy: Recreate` | Stops the old pod before starting the new one, so one pod writes the state file at a time |
| `replicas: 1` | One pod writes the state file |
| `terminationGracePeriodSeconds: <seconds>` | Gives the workload time to save its state after SIGTERM |

Host directories must be owned by the container's uid:

```
sudo mkdir -p /var/lib/<name>/data
sudo chown -R <uid>:<uid> /var/lib/<name>
```

The `hostPath` pins the pod to `compute-pi-1`.

## Egress

`k8s/cnp.yaml` allows DNS to CoreDNS plus the hosts the workload needs.

The registry needs **no** entry here. The kubelet pulls images, not the pod.

## Operating

```
kubectl -n slop get all,netpol,cnp,secrets
kubectl -n slop logs deploy/<name> -c <container> -f
kubectl -n slop rollout status deploy/<name>
hubble observe -n slop --verdict DROPPED --last 50
```

Use `-c <container>` with `logs`, and
`kubectl -n slop set image deploy/<name> <container>=<image>`.

## Troubleshooting

| Symptom | Cause |
|---|---|
| Pod `Pending` | Missing the `role=bots` toleration, or the Pi is NotReady |
| `CreateContainerConfigError` | Secret `<name>-keys` doesn't exist |
| Starts but every feed is empty | A host is missing from the workload's `k8s/cnp.yaml`. Check `hubble observe --verdict DROPPED` |
| `exec format error` | Image built for amd64 |
| State resets to a fresh session | `hostPath` empty or wrongly owned; check `ls -ln /var/lib/<name>/data` on the Pi |

Images come from the lab registry on the server (`192.168.0.194:5000`). Setup
notes are in `notes/09-registry.md`, local-only.
