# k8s/services

Namespace for small, long-running APIs that the homelab and agents call:
things other workloads use, rather than bots that act on their own. Bots go in
[`k8s/bots/`](bots.md), throwaway and AI-generated workloads in
[`k8s/slop/`](slop.md).

## Rules

- Default-deny egress. Every service needs its own `CiliumNetworkPolicy`.
- Ingress is open within the cluster. Callers in other namespaces still need an
  egress rule on their side, see [Calling a service](#calling-a-service).
- Pinned to `compute-pi-1` (`role=bots`), with the scheduling block from
  [index.md](index.md#deploying-to-the-pi).
- No secrets in git. Created by hand from the project's own `.env`.

## Files

This directory holds only what the namespace owns. Each service keeps its own
CNP, Deployment and Service in its repo's `k8s/` folder.

| File | Contains |
|---|---|
| `namespace.yaml` | Namespace `services` |
| `networkpolicy.yaml` | `default-deny-egress` |

## Install

```
cd k8s/services
kubectl apply -f namespace.yaml
kubectl apply -f networkpolicy.yaml
```

Do this once, before deploying any service into the namespace.

## Adding a service

1. Build for arm64 and push to the registry.
2. Create its secret, if it has a `.env`.
3. Apply its `CiliumNetworkPolicy`.
4. Apply its Deployment and Service.

```
kubectl -n services create secret generic <name>-env --from-env-file=<project-dir>/.env
kubectl apply -f <project-dir>/k8s/cnp.yaml
kubectl apply -f <project-dir>/k8s/deployment.yaml
kubectl apply -f <project-dir>/k8s/service.yaml
kubectl -n services get pods -o wide -w
```

A service is reachable in-cluster at `<name>.services.svc:<port>`. For LAN
access, give it a `NodePort` Service; it answers on every node's IP. NodePorts
are cluster-wide, so check `kubectl get svc -A` for a free one first.

## Calling a service

`bots` and `slop` are default-deny egress, so a pod there can't reach a service
until its own CNP allows it. Add this to the caller's egress list:

```yaml
- toEndpoints:
    - matchLabels:
        k8s:io.kubernetes.pod.namespace: services
        app: <name>
  toPorts:
    - ports:
        - port: "<port>"
          protocol: TCP
```

Cilium resolves the Service to its pod before applying policy, so the rule
names the pod's labels, not the Service. Calls by name also need the caller's
DNS rule, which every CNP already has.

## Operating

```
kubectl -n services get all,netpol,cnp,secrets
kubectl -n services logs deploy/<name> -f
kubectl -n services rollout restart deploy/<name>
hubble observe -n services --verdict DROPPED --last 50
```

Use `imagePullPolicy: Always` with a reused tag like `v1`. Then `rollout
restart` after a push picks up the rebuilt image. With `IfNotPresent`, the node
keeps running its cached copy of the tag.
