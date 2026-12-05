#!/usr/bin/env bash
# Setzt die Test-VM auf einen UTM-Snapshot zurück und wartet, bis SSH wieder erreichbar ist.
# Nutzung: scripts/vm-reset.sh [snapshot]   (Standard: Base-SIP)
set -euo pipefail

VM_NAME="${VM_NAME:-playbook testing}"
VM_HOST="${VM_HOST:-playbook-testing.local}"
VM_USER="${VM_USER:-user}"
SNAPSHOT="${1:-Base-SIP}"
TIMEOUT="${TIMEOUT:-120}"

# Snapshot-Operationen erfordern eine gestoppte VM. Harter Stopp ist ok, der Zustand wird ohnehin verworfen.
if [[ "$(utmctl status "${VM_NAME}")" != "stopped" ]]; then
  echo "Stoppe VM '${VM_NAME}'..."
  utmctl stop --force "${VM_NAME}"
  for ((i = 0; i < 30; i++)); do
    [[ "$(utmctl status "${VM_NAME}")" == "stopped" ]] && break
    sleep 1
  done
fi

echo "Stelle Snapshot '${SNAPSHOT}' von VM '${VM_NAME}' wieder her..."
utmctl snapshot restore "${VM_NAME}" --snapshot "${SNAPSHOT}"

if [[ "$(utmctl status "${VM_NAME}")" != "started" ]]; then
  echo "Starte VM..."
  utmctl start "${VM_NAME}"
fi

echo -n "Warte auf SSH (${VM_USER}@${VM_HOST})"
for ((i = 0; i < TIMEOUT; i += 2)); do
  if ssh -o BatchMode=yes -o ConnectTimeout=2 "${VM_USER}@${VM_HOST}" true 2>/dev/null; then
    echo " bereit."
    exit 0
  fi
  echo -n "."
  sleep 2
done

echo " Timeout nach ${TIMEOUT}s." >&2
exit 1
