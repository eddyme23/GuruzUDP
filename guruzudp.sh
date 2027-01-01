#!/usr/bin/env bash
set -euo pipefail
[[ $EUID == 0 ]] || { echo 'Run as root.' >&2; exit 1; }
dir=/usr/local/lib/guruzudp
state=/etc/frimps-v6
case "${1:-}" in
  ""|menu)
    exec bash "$dir/menu.sh"
    ;;
  hysteria1|zivpn|ssh)
    protocol="$1"; shift
    if [[ $protocol == ssh ]]; then
      case "${1:-}" in create|renew|delete|list|cleanup) ;; *) exit 2;; esac
    fi
    exec bash "$dir/$protocol-accounts.sh" "$@"
    ;;
  status)
    systemctl --no-pager status hysteria1-server zivpn frimps-udp-custom frimps-badvpn frimps-socksip frimps-socksip-network frimps-v6-udp-routing
    ;;
  cleanup)
    today="$(date -u +%F)"
    for proto in hysteria1 zivpn; do
      field=name; [[ $proto != zivpn ]] || field=password
      while IFS= read -r account; do
        V6_DELETE_EXPIRED_ONLY=1 bash "$dir/$proto-accounts.sh" delete "$account"
      done < <(jq -r --arg today "$today" --arg field "$field" '.[] | select(.expiresAt < $today) | .[$field]' "$state/$proto-users.json")
    done
    bash "$dir/ssh-accounts.sh" cleanup
    ;;
  *)
    cat <<'HELP'
GuruzUDP
  guruzudp          Open interactive menu
  guruzudp --help   Show command usage
  guruzudp hysteria1 create NAME DAYS [PASSWORD]
  guruzudp zivpn create PASSWORD DAYS
  guruzudp ssh create NAME DAYS
  guruzudp {hysteria1|zivpn|ssh} {list|renew|delete}
  guruzudp status
Ports (UDP)
  Hysteria 1    20000-50000
  ZiVPN          6000-19999
  UDP Custom    50001-65535
  SocksIP        1195-3999
HELP
    ;;
esac
