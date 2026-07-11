#!/usr/bin/env bash
set -Eeuo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "ERROR: run as root"
  exit 1
fi

TS="$(date +%Y%m%d-%H%M%S)"
BACKUP_DIR="/root/docker-nofile-backup-$TS"
mkdir -p "$BACKUP_DIR"

DAEMON_JSON="/etc/docker/daemon.json"

echo "== Docker nofile optimizer =="
echo "Backup dir: $BACKUP_DIR"
echo ""

if [[ -f "$DAEMON_JSON" ]]; then
  cp -a "$DAEMON_JSON" "$BACKUP_DIR/daemon.json.bak"
  echo "Backup: $DAEMON_JSON"
fi

python3 - <<'PY'
import json
from pathlib import Path

path = Path("/etc/docker/daemon.json")
path.parent.mkdir(parents=True, exist_ok=True)

if path.exists() and path.read_text().strip():
    data = json.loads(path.read_text())
else:
    data = {}

data.setdefault("default-ulimits", {})
data["default-ulimits"]["nofile"] = {
    "Name": "nofile",
    "Hard": 1048576,
    "Soft": 1048576
}

path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n")
print(path.read_text())
PY

echo ""
echo "Validating Docker config..."
dockerd --validate --config-file "$DAEMON_JSON"

echo ""
echo "Reloading systemd and restarting Docker..."
systemctl daemon-reload
systemctl restart docker

echo ""
echo "Docker default ulimits:"
docker info 2>/dev/null | sed -n '/Default Ulimits/,+10p' || true

echo ""
echo "Done."
echo "Important: existing containers need recreate/restart to inherit new limits."
