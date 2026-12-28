# k8s/bots

Namespace for long-running bots. Throwaway and AI-generated workloads go in
[`k8s/slop/`](slop.md) instead.

## Files

| File | Contains |
|---|---|
| `namespace.yaml` | Namespace `bots` |
| `networkpolicy.yaml` | `default-deny-egress` |
| `serviceaccount.yaml` | ServiceAccount `bot-monitor` |
| `role.yaml` | Role + RoleBinding `bot-monitor` |

## Install

```
cd k8s/bots
kubectl apply -f namespace.yaml
kubectl apply -f networkpolicy.yaml
kubectl apply -f serviceaccount.yaml
kubectl apply -f role.yaml
```

## Adding a bot

1. Build for arm64 and push to the registry.
2. Write a `CiliumNetworkPolicy` allowing DNS plus the hosts it needs.
3. Write the Deployment with the scheduling block for the Pi.
4. Apply the policy, then the Deployment.

Steps 1 and 3, and the reason step 2 can't be skipped, are in
[index.md](index.md). If the bot keeps state in a file, also set
`strategy: {type: Recreate}` and `replicas: 1`, explained in
[slop.md](slop.md#state-on-disk).

## default-deny-egress

```yaml
podSelector: {}
policyTypes: ["Egress"]
```

Empty `podSelector` selects every pod in the namespace, and no `egress` block
means nothing is allowed out. `k8s/slop/cnp-tradingbot.yaml` is a working
example of opening it back up.

## bot-monitor ServiceAccount

For a monitor/control app. Grants, within `bots` only:

| Resource | Verbs |
|---|---|
| `pods` | get, list, watch |
| `pods/log` | get |
| `deployments` | get, list, watch, patch |

Use it by setting `serviceAccountName: bot-monitor` on a pod.

Not granted: `create`, `delete`, `exec`, secrets, nodes, or anything in another
namespace. It's a Role, not a ClusterRole, so it stops at the namespace
boundary.

**`patch` on deployments is broad.** It's there so the app can trigger a
rollout restart, but the same verb can change the image, replica count or
command. If you build the app, have the backend send fixed pre-written patches
rather than passing through a patch body from a client.

## Operating

```
kubectl -n bots get all,netpol,cnp
kubectl -n bots logs deploy/<name> -f
kubectl -n bots rollout restart deploy/<name>
kubectl -n bots rollout status deploy/<name>
kubectl -n bots rollout undo deploy/<name>
```

## Troubleshooting

| Symptom | Cause |
|---|---|
| Pod `Pending`, no events about resources | Missing the `role=bots` toleration |
| Pod runs but every request fails | No CiliumNetworkPolicy, so DNS is blocked |
| `exec format error` | Image built for amd64, not arm64 |
| `ErrImageNeverPull` | `imagePullPolicy: Never` with no local image |
| Pods stuck `Terminating` for days | The node is NotReady; a pod is only removed once its own kubelet confirms. `kubectl get ds` discounts pods on NotReady nodes, `get pods` doesn't. Trust `get ds` |
