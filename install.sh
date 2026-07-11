#!/usr/bin/env bash
set -Eeuo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "ERROR: run as root"
  exit 1
fi

BASE_URL="https://raw.githubusercontent.com/RetroManage/optimizer/main"
TMP_DIR="$(mktemp -d)"

cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

echo "== Downloading optimizer files =="

for file in   xray-node-optimize.sh   docker-nofile-optimize.sh   run-exact.sh
do
  echo "Downloading: $file"
  curl -fsSL     --retry 3     --retry-delay 2     --connect-timeout 15     "$BASE_URL/$file"     -o "$TMP_DIR/$file"
done

chmod 0755   "$TMP_DIR/xray-node-optimize.sh"   "$TMP_DIR/docker-nofile-optimize.sh"   "$TMP_DIR/run-exact.sh"

echo ""
echo "== Starting installation and applying optimizations =="
bash "$TMP_DIR/run-exact.sh"
