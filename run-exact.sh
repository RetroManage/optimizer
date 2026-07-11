#!/usr/bin/env bash
set -Eeuo pipefail

install -m 0755 "$(dirname "$0")/xray-node-optimize.sh" /root/xray-node-optimize.sh
bash /root/xray-node-optimize.sh

RESERVED_PORTS="22,80,443,2053,2083,2087,2096,7982,8080,8443,8880,9443,11000,52050,52051" RESTART_SERVICES=1 bash /root/xray-node-optimize.sh

install -m 0755 "$(dirname "$0")/docker-nofile-optimize.sh" /root/docker-nofile-optimize.sh
bash /root/docker-nofile-optimize.sh

pg-node restart
