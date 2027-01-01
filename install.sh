#!/usr/bin/env bash
set -euo pipefail
umask 077
[[ $EUID == 0 ]] || { echo 'Run as root.' >&2; exit 1; }
[[ $(uname -m) == x86_64 ]] || { echo 'Linux x86_64 required.' >&2; exit 1; }
source /etc/os-release
case "$ID:$VERSION_ID" in
  debian:12|debian:13|ubuntu:20.04|ubuntu:22.04|ubuntu:24.04|ubuntu:26.04) ;;
  *) echo 'Use Debian 12/13 or Ubuntu 20.04/22.04/24.04/26.04 LTS.' >&2; exit 1 ;;
esac
[[ $(cat /proc/1/comm) == systemd ]] || { echo 'systemd required.' >&2; exit 1; }
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
state=/etc/frimps-v6
target=/usr/local/lib/guruzudp
domain="${1:-}"
[[ $domain =~ ^[A-Za-z0-9][A-Za-z0-9.-]*$ ]] || { echo 'Usage: bash install.sh HOSTNAME [CERT KEY]' >&2; exit 1; }
[[ $# == 1 || $# == 3 ]] || exit 1
apt-get -o Acquire::Retries=3 -o APT::Update::Error-Mode=any update
DEBIAN_FRONTEND=noninteractive apt-get -o Acquire::Retries=3 install -y ca-certificates curl jq openssl iproute2 nftables iptables conntrack openssh-server python3 procps util-linux build-essential cmake libcrypt1
install -d -m 700 "$state" "$target" /usr/local/libexec /etc/certificates
if [[ $# == 3 ]]; then
  cert="$(realpath "$2")"; key="$(realpath "$3")"
elif [[ -r "$state/runtime.env" ]]; then
  source "$state/runtime.env"
  cert="$V6_STORED_CERT_FILE"; key="$V6_STORED_KEY_FILE"
else
  source "$script_dir/certificate-setup.sh"
  select_certificate "$domain"
fi
openssl x509 -in "$cert" -noout
openssl pkey -in "$key" -noout
[[ "$(openssl x509 -in "$cert" -pubkey -noout)" == "$(openssl pkey -in "$key" -pubout)" ]] || { echo 'Certificate/key mismatch.' >&2; exit 1; }
openssl x509 -in "$cert" -noout -checkhost "$domain" | grep -Fqx "Hostname $domain does match certificate" || { echo 'Certificate does not match the domain.' >&2; exit 1; }
printf 'V6_STORED_CERT_FILE=%q\nV6_STORED_KEY_FILE=%q\n' "$cert" "$key" > "$state/runtime.env"
if [[ ! -s "$state/service-options.env" ]]; then
  obfs="${GURUZ_OBFS:-frimps-9d4a7f21}"
  [[ $obfs =~ ^[A-Za-z0-9._-]{1,64}$ ]] || exit 1
  printf 'V6_HYSTERIA1_OBFS=%q\nV6_ZIVPN_OBFS=%q\n' "$obfs" "$obfs" > "$state/service-options.env"
fi
source "$state/service-options.env"
export V6_HYSTERIA1_OBFS V6_ZIVPN_OBFS
export V6_CERT_FILE="$cert" V6_KEY_FILE="$key"
jq -n --arg domain "$domain" '{schema:1,primaryDomain:$domain,protocols:["hysteria1","zivpn","udp-custom","socksip"],udpCustomRanges:["50001-65535"],socksipRanges:["1195-3999"]}' > "$state/routes.json"
if ! command -v sing-box >/dev/null; then
  package="$(mktemp)"
  trap 'rm -f "$package"' EXIT
  curl -fL --retry 3 -o "$package" https://github.com/SagerNet/sing-box/releases/download/v1.14.11/sing-box_1.14.11_linux_amd64.deb
  printf '%s  %s\n' 804509e76b4c4b5fe75cf17c016a2f9849233f0482811e86a99097be678653e6 "$package" | sha256sum -c -
  dpkg -i "$package" || apt-get -f install -y
fi
if [[ "$script_dir" != "$target" ]]; then
  install -m 700 "$script_dir"/*.sh "$script_dir"/*.py "$target/"
  install -Dm700 "$script_dir/socksip-prebuilt/udpServer-linux-amd64" "$target/socksip-prebuilt/udpServer-linux-amd64"
fi
install -m 700 "$target/udp-routing.sh" /usr/local/libexec/frimps-v6-udp-routing
cat > /etc/systemd/system/frimps-v6-udp-routing.service <<'UNIT'
[Unit]
Description=GuruzUDP UDP ingress policy
Wants=network-online.target
After=network-online.target nftables.service netfilter-persistent.service
[Service]
Type=oneshot
ExecStart=/usr/local/libexec/frimps-v6-udp-routing apply
ExecStop=/usr/local/libexec/frimps-v6-udp-routing remove
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable --now frimps-v6-udp-routing.service
systemctl restart frimps-v6-udp-routing.service
export V6_ZIVPN_PASSWORD="${GURUZ_PASSWORD:-$(openssl rand -hex 16)}"
[[ $V6_ZIVPN_PASSWORD =~ ^[A-Za-z0-9._-]{1,64}$ ]] || exit 1
bash "$target/hysteria1-install.sh"
bash "$target/zivpn-install.sh"
bash "$target/udp-custom-install.sh"
bash "$target/socksip-install.sh"
systemctl enable --now ssh frimps-badvpn frimps-socksip-network frimps-socksip frimps-udp-custom zivpn
systemctl restart frimps-badvpn frimps-udp-custom frimps-socksip zivpn
if [[ $(jq length "$state/hysteria1-users.json") == 0 && $(jq length "$state/zivpn-users.json") != 0 ]]; then
  password="$(jq -er '.[0].password' "$state/zivpn-users.json")"
  bash "$target/hysteria1-accounts.sh" create "$password" 365 "$password"
else
  systemctl enable --now hysteria1-server
fi
for service in frimps-socksip frimps-socksip-network frimps-badvpn frimps-udp-custom zivpn; do
  systemctl is-active --quiet "$service"
done
install -m 755 "$target/guruzudp.sh" /usr/local/bin/guruzudp
ln -sfnT /usr/local/bin/guruzudp /usr/local/bin/menu
cat > /etc/systemd/system/guruzudp-expiry.service <<'UNIT'
[Service]
Type=oneshot
ExecStart=/usr/local/bin/guruzudp cleanup
UNIT
cat > /etc/systemd/system/guruzudp-expiry.timer <<'UNIT'
[Timer]
OnCalendar=hourly
Persistent=true
[Install]
WantedBy=timers.target
UNIT
systemctl daemon-reload
systemctl enable --now guruzudp-expiry.timer
if [[ $cert == /etc/letsencrypt/live/*/fullchain.pem ]]; then
  install -Dm700 "$target/certificate-renew-hook.sh" /etc/letsencrypt/renewal-hooks/deploy/guruzudp-restart
  if command -v certbot >/dev/null; then systemctl enable --now certbot.timer; fi
fi
systemctl is-active --quiet hysteria1-server
systemctl is-active --quiet frimps-v6-udp-routing
echo 'GuruzUDP installed. Type menu to open the interactive dashboard.'
