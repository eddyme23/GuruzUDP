#!/usr/bin/env bash
# Run as root on an installed GuruzUDP test VPS.
set -euo pipefail
state=/etc/frimps-v6
for service in frimps-v6-udp-routing hysteria1-server zivpn frimps-udp-custom frimps-badvpn frimps-socksip-network frimps-socksip; do
  systemctl is-active --quiet "$service"
  systemctl is-enabled --quiet "$service"
done
rules="$(nft list table ip frimps_v6_udp)"
for rule in 'udp dport 1195-3999 dnat to 169.254.240.2' 'udp dport 6000-19999 dnat to :5667' 'udp dport 20000-50000 dnat to :36712' 'udp dport 50001-65535 dnat to :36717'; do
  grep -Fq "$rule" <<<"$rules"
done
jq -e '.socksipRanges == ["1195-3999"] and .udpCustomRanges == ["50001-65535"]' "$state/routes.json" >/dev/null
for port in 5667 36712 36717; do
  ss -H -lun "sport = :$port" | grep -q .
done
ss -H -ltn 'sport = :7300' | grep -q '127.0.0.1'
ip netns exec frimps-socksip ip -4 addr show sipns0 | grep -q '169.254.240.2/30'
ip netns exec frimps-socksip ip -4 addr show tun0 | grep -q '10.0.0.1/8'
ip netns exec frimps-socksip ip route | grep -q 'default via 169.254.240.1'
ip netns exec frimps-socksip sysctl -n net.ipv4.ip_forward | grep -qx 1
sha256sum -c --status <<< 'b5d5df81ebfcc331ac523fdaebd18d56b1bb52e40a4ff9f3dbe878cc3c451563  /etc/frimps-socksip/udpServer'
sing-box check -c /etc/hysteria1/config.json
echo 'PASS: service state, listeners, four exact public UDP ranges, SocksIP namespace and Hysteria 1 configuration.'
