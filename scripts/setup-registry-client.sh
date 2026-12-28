#!/usr/bin/env bash
#
# Configure this node's containerd to pull from the lab registry over plain
# HTTP. Run on every new worker node.
#
#   sudo bash setup-registry-client.sh [registry-host:port]
#
# Defaults to 192.168.0.194:5000. Idempotent: safe to re-run.
#
# The non-obvious part is config_path. containerd ships it as a colon-separated
# pair of directories, which it reads as one literal path that does not exist,
# so hosts.toml is silently ignored and every pull falls back to HTTPS. The
# plugin key also moved between majors: 1.x uses io.containerd.grpc.v1.cri,
# 2.x uses io.containerd.cri.v1.images.
#
set -euo pipefail

REGISTRY="${1:-192.168.0.194:5000}"
CERTS_D="/etc/containerd/certs.d"
CFG="/etc/containerd/config.toml"

[[ $EUID -eq 0 ]] || { echo "must run as root (sudo)"; exit 1; }
command -v containerd >/dev/null || { echo "containerd not installed"; exit 1; }

echo "registry:   $REGISTRY"
echo "containerd: $(containerd --version)"
echo

# Tell containerd to use HTTP for this registry.
install -d -m 0755 "$CERTS_D/$REGISTRY"
cat > "$CERTS_D/$REGISTRY/hosts.toml" <<EOF
server = "http://$REGISTRY"

[host."http://$REGISTRY"]
  capabilities = ["pull", "resolve"]
  skip_verify = true
EOF
echo "wrote $CERTS_D/$REGISTRY/hosts.toml"

cp -a "$CFG" "$CFG.bak-$(date +%Y%m%d-%H%M%S)"

# Point config_path at a single directory, whichever plugin key this major uses.
python3 - "$CFG" "$CERTS_D" <<'PY'
import io, re, sys
cfg, certs_d = sys.argv[1], sys.argv[2]
s = io.open(cfg, encoding="utf-8").read()
orig = s

hdr = re.search(
    r"^(\s*)\[plugins\.['\"]io\.containerd\.(?:cri\.v1\.images|grpc\.v1\.cri)['\"]\.registry\]\s*$",
    s, re.M)

if hdr:
    indent = hdr.group(1) + "  "
    start = hdr.end()
    nxt = re.search(r"^\s*\[", s[start:], re.M)
    end = start + (nxt.start() if nxt else len(s) - start)
    body = s[start:end]
    if re.search(r"^\s*config_path\s*=", body, re.M):
        body = re.sub(r"^\s*config_path\s*=.*$",
                      f"{indent}config_path = '{certs_d}'", body, count=1, flags=re.M)
    else:
        body = f"\n{indent}config_path = '{certs_d}'" + body
    s = s[:start] + body + s[end:]
elif re.search(r"^version\s*=\s*3", s, re.M):
    s += ("\n[plugins.'io.containerd.cri.v1.images'.registry]\n"
          f"  config_path = '{certs_d}'\n")
else:
    s += ('\n[plugins."io.containerd.grpc.v1.cri".registry]\n'
          f'  config_path = "{certs_d}"\n')

if s != orig:
    io.open(cfg, "w", encoding="utf-8").write(s)
    print("config_path set")
else:
    print("config_path already correct")
PY

grep -n -A2 "\.registry\]" "$CFG" | head -6

# Running containers survive this; their shims are separate processes.
echo
echo "restarting containerd"
systemctl restart containerd
sleep 6
systemctl is-active containerd

echo
echo "verifying via CRI"
if ! command -v crictl >/dev/null; then
  echo "crictl not installed; cannot verify. Install it or test with a real pull."
  exit 0
fi

# Force a resolve with a tag that cannot exist; ctr and curl never read this config.
out="$(crictl pull "$REGISTRY/_setup-probe:nope" 2>&1 || true)"
if grep -qi "not found\|manifest unknown\|NotFound" <<<"$out"; then
  echo "PASS: registry reached over HTTP (404 for a tag that cannot exist)"
elif grep -qi "HTTP response to HTTPS" <<<"$out"; then
  echo "FAIL: hosts.toml still not read"; echo "$out"; exit 1
else
  echo "UNCLEAR, check manually:"; echo "$out"; exit 1
fi
