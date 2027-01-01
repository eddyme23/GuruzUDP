#!/usr/bin/env bash
set -euo pipefail
state=/etc/frimps-v6
[[ -r "$state/runtime.env" && -n ${RENEWED_LINEAGE:-} ]] || exit 0
source "$state/runtime.env"
[[ $V6_STORED_CERT_FILE == "$RENEWED_LINEAGE/fullchain.pem" ]] || exit 0
systemctl restart hysteria1-server zivpn
