#!/usr/bin/env bash
#
# Start the lab image registry. Run once, on the server.
#
#   bash setup-registry-server.sh [lan-ip] [data-dir]
#
# No sudo and no containerd changes needed: pushes go through Docker, not
# containerd, so the control plane is never restarted for this.
# Idempotent: safe to re-run.
#
set -euo pipefail

LAN_IP="${1:-192.168.0.194}"
DATA_DIR="${2:-$HOME/registry-data}"
NAME="lab-registry"

command -v docker >/dev/null || { echo "docker not installed"; exit 1; }
ip -4 -o addr show | grep -qw "$LAN_IP" || { echo "$LAN_IP is not an address on this host"; exit 1; }

# A plain directory, not a named volume, so `docker volume prune` cannot reach it.
mkdir -p "$DATA_DIR"

if docker ps -a --format '{{.Names}}' | grep -qx "$NAME"; then
  echo "$NAME exists; starting if stopped"
  docker start "$NAME" >/dev/null
else
  # Loopback and the LAN IP only; 0.0.0.0 would also publish it on every Docker bridge.
  docker run -d --restart=always --name "$NAME" \
    -p 127.0.0.1:5000:5000 \
    -p "$LAN_IP:5000:5000" \
    -v "$DATA_DIR:/var/lib/registry" \
    registry:2 >/dev/null
  echo "started $NAME"
fi

sleep 3
docker ps --filter "name=$NAME" --format '{{.Names}}  {{.Status}}  {{.Ports}}'

echo
for target in "127.0.0.1:5000" "$LAN_IP:5000"; do
  printf '%-22s ' "$target"
  curl -fsS "http://$target/v2/" >/dev/null 2>&1 && echo "OK" || { echo "FAILED"; exit 1; }
done

echo
echo "push:  localhost:5000/<name>:<tag>"
echo "pull:  $LAN_IP:5000/<name>:<tag>"
echo "Docker allows plain HTTP only to localhost; the registry keys on"
echo "repository path, not host, so both names are the same image."
echo
echo "Next: run scripts/setup-registry-client.sh on every worker node."
