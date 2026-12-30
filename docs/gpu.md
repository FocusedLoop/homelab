# k8s/gpu

Makes the RTX 3090 in `joshuaserver` schedulable as `nvidia.com/gpu`.

## Files

| File | Contains |
|---|---|
| `runtimeclass.yaml` | RuntimeClass `nvidia` |
| `nvidia-device-plugin.yml` | Device plugin DaemonSet (upstream v0.20.1 + `runtimeClassName: nvidia`) |

## Install

Host side first. This is already done on `joshuaserver`:

```
sudo nvidia-ctk runtime configure --runtime=containerd
sudo systemctl restart containerd
kubectl label node joshuaserver gpu=nvidia
```

`nvidia-ctk` adds an `nvidia` runtime to containerd. **The default stays
`runc`**, so nothing gets GPU access unless it asks.

Then:

```
cd k8s/gpu
kubectl apply -f runtimeclass.yaml
kubectl apply -f nvidia-device-plugin.yml
```

## Requesting a GPU

```yaml
spec:
  runtimeClassName: nvidia
  containers:
    - name: app
      image: nvidia/cuda:12.8.1-base-ubuntu24.04
      resources:
        limits:
          nvidia.com/gpu: 1
```

Both lines are needed. `runtimeClassName` selects the nvidia container runtime;
the resource limit reserves the card.

**No `nodeSelector` required.** The RuntimeClass adds `gpu=nvidia` to the pod's
`nodeSelector`, which places GPU pods on the server.

`k8s/examples/gpu-test.yaml` is a working pod that runs `nvidia-smi`.

## Verifying

```
kubectl get runtimeclass
kubectl -n kube-system get ds nvidia-device-plugin-daemonset
kubectl describe node joshuaserver | grep -A3 Allocatable
```

`Allocatable` should list `nvidia.com/gpu: 1`.

From inside a pod, `nvidia-smi` should report the 3090 and driver 580.178.04.

## Limits

- **One GPU, allocated exclusively.** A second pod requesting
  `nvidia.com/gpu: 1` stays `Pending` with `Insufficient nvidia.com/gpu` until
  the first exits. No time-slicing; the 3090 doesn't support MIG.
- **No preemption at equal priority.** A long-running pod holds the card and
  other GPU pods queue.
- **First pull is slow.** CUDA base images are large and come from the
  internet, not the local registry.
- **Driver and toolkit are host state.** Upgrading the driver on the server can
  break GPU pods.

## Troubleshooting

| Symptom | Cause |
|---|---|
| Pod `Pending`, `Insufficient nvidia.com/gpu` | Another pod holds the card, or the device plugin isn't running |
| `nvidia-smi: command not found` | Image has no CUDA userspace. Use an `nvidia/cuda` base |
| Pod runs but sees no GPU | `runtimeClassName: nvidia` missing |
| `Allocatable` has no `nvidia.com/gpu` | Device plugin not ready, or `nvidia-ctk` not run on the host |
