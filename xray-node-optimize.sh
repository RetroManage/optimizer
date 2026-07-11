#!/usr/bin/env bash
set -Eeuo pipefail

# Xray / high-load node optimizer
# Compatible with Ubuntu 22.04 / 24.04
# Does not depend on network interface name.
#
# Optional:
#   RESERVED_PORTS="22,80,443,2053,2083,2087,2096,7982,8080,8443,8880,9443,11000,52050,52051" bash /root/xray-node-optimize.sh
#   RESTART_SERVICES=1 bash /root/xray-node-optimize.sh

if [[ $EUID -ne 0 ]]; then
  echo "ERROR: run as root"
  exit 1
fi

TS="$(date +%Y%m%d-%H%M%S)"
BACKUP_DIR="/root/xray-opt-backup-$TS"
mkdir -p "$BACKUP_DIR"

RESERVED_PORTS="${RESERVED_PORTS:-22,80,443,2053,2083,2087,2096,7982,8080,8443,8880,9443,11000,52050,52051}"
RESTART_SERVICES="${RESTART_SERVICES:-0}"

echo "== Xray high-load optimizer =="
echo "Backup dir: $BACKUP_DIR"
echo "Reserved ports: $RESERVED_PORTS"
echo ""

if [[ -f /etc/os-release ]]; then
  . /etc/os-release
  echo "OS: ${PRETTY_NAME:-unknown}"
fi

DEFAULT_IFACE="$(ip -o -4 route show to default 2>/dev/null | awk '{print $5; exit}' || true)"
if [[ -n "$DEFAULT_IFACE" ]]; then
  echo "Default interface: $DEFAULT_IFACE"
else
  echo "Default interface: not detected"
fi

echo ""
echo "Creating backups..."

for f in \
  /etc/sysctl.d/90-xray-highload.conf \
  /etc/sysctl.d/99-z-xray-final.conf \
  /etc/security/limits.conf
do
  if [[ -f "$f" ]]; then
    cp -a "$f" "$BACKUP_DIR/$(basename "$f").bak"
    echo "Backup: $f"
  fi
done

echo ""
echo "Writing sysctl tuning..."

cat > /etc/sysctl.d/90-xray-highload.conf <<EOF_SYSCTL
# Xray / high connection tuning
# Generated: $TS

# BBR + fq
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr

# Queues / backlog
net.core.somaxconn = 65535
net.ipv4.tcp_max_syn_backlog = 65535
net.core.netdev_max_backlog = 250000

# Buffers
net.core.rmem_max = 134217728
net.core.wmem_max = 134217728
net.core.rmem_default = 1048576
net.core.wmem_default = 1048576
net.ipv4.tcp_rmem = 4096 1048576 134217728
net.ipv4.tcp_wmem = 4096 1048576 134217728
net.ipv4.tcp_moderate_rcvbuf = 1
net.ipv4.tcp_window_scaling = 1

# Ports / connections
net.ipv4.ip_local_port_range = 1024 65000
net.ipv4.ip_local_reserved_ports = $RESERVED_PORTS
net.ipv4.tcp_max_tw_buckets = 2000000
net.ipv4.tcp_fin_timeout = 15

# TCP behavior
net.ipv4.tcp_sack = 1
net.ipv4.tcp_dsack = 1
net.ipv4.tcp_timestamps = 1
net.ipv4.tcp_slow_start_after_idle = 0
net.ipv4.tcp_mtu_probing = 1
net.ipv4.tcp_fastopen = 3

# Keepalive
net.ipv4.tcp_keepalive_time = 600
net.ipv4.tcp_keepalive_intvl = 60
net.ipv4.tcp_keepalive_probes = 5

# Security / sanity
net.ipv4.tcp_syncookies = 1
net.ipv4.conf.all.rp_filter = 2
net.ipv4.conf.default.rp_filter = 2
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.all.accept_source_route = 0

# File limits
fs.file-max = 2097152
fs.nr_open = 2097152

# VM
vm.swappiness = 10
EOF_SYSCTL

chmod 0644 /etc/sysctl.d/90-xray-highload.conf

# Final override because some providers have 99-*.conf files that override rp_filter.
cat > /etc/sysctl.d/99-z-xray-final.conf <<'EOF_FINAL'
# Final overrides for multi-IP / high-load Xray node
net.ipv4.conf.all.rp_filter = 2
net.ipv4.conf.default.rp_filter = 2
EOF_FINAL

chmod 0644 /etc/sysctl.d/99-z-xray-final.conf

echo ""
echo "Updating /etc/security/limits.conf..."

LIMITS_BLOCK="
# Xray high connection limits
* soft nofile 1048576
* hard nofile 1048576
root soft nofile 1048576
root hard nofile 1048576
"

if ! grep -q "Xray high connection limits" /etc/security/limits.conf 2>/dev/null; then
  cp -a /etc/security/limits.conf "$BACKUP_DIR/limits.conf.before-nofile" 2>/dev/null || true
  printf "%s\n" "$LIMITS_BLOCK" >> /etc/security/limits.conf
fi

chmod 0644 /etc/security/limits.conf

echo ""
echo "Creating systemd LimitNOFILE overrides if services exist..."

SERVICES=("xray" "main" "pg-node-service")

for svc in "${SERVICES[@]}"; do
  if systemctl list-unit-files "${svc}.service" >/dev/null 2>&1; then
    mkdir -p "/etc/systemd/system/${svc}.service.d"
    cat > "/etc/systemd/system/${svc}.service.d/override.conf" <<'EOF_SERVICE'
[Service]
LimitNOFILE=1048576
EOF_SERVICE
    echo "LimitNOFILE override written for: $svc"
  else
    echo "Service not found, skipped: $svc"
  fi
done

systemctl daemon-reload

echo ""
echo "Applying sysctl..."
sysctl --system

echo ""
echo "Final checks:"
for key in \
  net.ipv4.tcp_congestion_control \
  net.core.default_qdisc \
  net.core.somaxconn \
  net.ipv4.tcp_max_syn_backlog \
  net.core.netdev_max_backlog \
  net.ipv4.ip_local_port_range \
  net.ipv4.ip_local_reserved_ports \
  net.ipv4.tcp_max_tw_buckets \
  net.ipv4.conf.all.rp_filter \
  net.ipv4.conf.default.rp_filter \
  fs.file-max \
  fs.nr_open
do
  sysctl "$key" || true
done

echo ""
echo "Current connection summary:"
ss -s || true

if [[ -n "$DEFAULT_IFACE" ]]; then
  echo ""
  echo "Interface stats for $DEFAULT_IFACE:"
  ip -s link show "$DEFAULT_IFACE" || true
fi

echo ""
echo "Open-file limits for running services:"
for svc in "${SERVICES[@]}"; do
  pid="$(pidof "$svc" 2>/dev/null || true)"
  if [[ -n "$pid" ]]; then
    first_pid="$(awk '{print $1}' <<< "$pid")"
    echo "[$svc] PID: $first_pid"
    grep "Max open files" "/proc/$first_pid/limits" || true
  fi
done

if [[ "$RESTART_SERVICES" == "1" ]]; then
  echo ""
  echo "Restarting detected services..."
  for svc in "${SERVICES[@]}"; do
    if systemctl is-active --quiet "$svc"; then
      systemctl restart "$svc"
      echo "Restarted: $svc"
    fi
  done
else
  echo ""
  echo "Services were NOT restarted."
  echo "To apply systemd LimitNOFILE immediately, run:"
  echo "  systemctl restart xray main pg-node-service"
  echo "or run this script next time with:"
  echo "  RESTART_SERVICES=1 bash /root/xray-node-optimize.sh"
fi

echo ""
echo "Done."
echo "Backup saved at: $BACKUP_DIR"
