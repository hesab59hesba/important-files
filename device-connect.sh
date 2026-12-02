#!/usr/bin/env bash
# Establishes a stable adb connection for local runs.
#
#   scripts/device-connect.sh                # uses $LUMIO_DEVICE_IP or 192.168.100.171
#   scripts/device-connect.sh 10.181.131.249 # explicit phone IP
#   scripts/device-connect.sh -p 38965 1.2.3.4
#
# Static port (preferred): after ONE `adb tcpip 5555` from USB (per reboot)
# the phone listens on tcp/5555; wireless-debugging port rotation no longer
# matters. Falls back to the dynamic wireless-debugging port via -p.
# Then run: scripts/local-run.sh -d <IP>:5555 --dart-define=AGNES_API_KEY=...
set -euo pipefail

PORT=5555
IP="${LUMIO_DEVICE_IP:-192.168.100.30}"
DYN=0

while getopts "p:" opt; do
  case "$opt" in
    p) DYN_PORT="$OPTARG"; DYN=1 ;;
    *) echo "usage: $0 [-p wireless-port] [ip]" >&2; exit 64 ;;
  esac
done
[ $# -gt "$((OPTIND - 1))" ] && IP="${*:$OPTIND}"

connect() {
  if timeout 15 adb connect "$1" >/dev/null 2>&1; then
    if adb devices | awk '{print $1" "$2}' | grep -Fxq "$1 device"; then
      echo "[device] connected: $1"
      return 0
    fi
  fi
  return 1
}

DEVICE="$IP:$PORT"
if [ "$DYN" = 1 ]; then
  DEVICE="$IP:$DYN_PORT"
elif ! connect "$DEVICE"; then
  echo "[device] tcp/5555 refused on $IP — adbd tcpip is off (rebooted or never set)." >&2
  echo "  One-time fix: plug the phone into any PC with adb and run:" >&2
  echo "      adb tcpip 5555" >&2
  echo "  Then retry. Meanwhile, a wireless-debugging session still works:" >&2
  echo "      scripts/device-connect.sh -p <port-shown-under-Wireless-debugging>" >&2
  exit 2
fi

adb -s "$DEVICE" shell getprop ro.product.model >/dev/null 2>&1 || {
  echo "[device] connected but unresponsive — screen may be too asleep; wake the phone." >&2
  exit 3
}
MODEL=$(adb -s "$DEVICE" shell getprop ro.product.model | tr -d '\r')
echo "[device] $DEVICE — $MODEL"
