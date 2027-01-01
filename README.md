# GuruzUDP

Standalone Hysteria 1, ZiVPN, UDP Custom and SocksIP installer derived from ENG (d9099ab).

## Install on a fresh Linux VPS (amd64)

The installer accepts Debian 12/13 and Ubuntu 20.04, 22.04, 24.04 and 26.04 LTS. Ubuntu 24.04 LTS is the recommended Ubuntu starting point. Full runtime compatibility must be verified on each release.

Run as root with an IPv4 address and a hostname pointing to the VPS:

```bash
apt-get update && apt-get install -y git
git clone https://github.com/eddyme23/GuruzUDP.git
cd GuruzUDP
bash install.sh vpn.example.com
```

The installer generates a self-signed TLS certificate for Hysteria 1 and ZiVPN. Configure clients to trust that certificate, or use an existing trusted certificate and matching key:

```bash
bash install.sh vpn.example.com /path/fullchain.pem /path/privkey.pem
```

The initial shared Hysteria 1 and ZiVPN password is generated automatically and displayed during first installation. Set GURUZ_PASSWORD and GURUZ_OBFS before the first installation to supply your own credentials. Keep any output containing credentials private.

## Ports

| Protocol | Public UDP ports | Backend |
| --- | --- | --- |
| SocksIP | 1195â€“3999 | 169.254.240.2 (same port) |
| ZiVPN | 6000â€“19999 | 5667 |
| Hysteria 1 | 20000â€“50000 | 36712 |
| UDP Custom | 50001â€“65535 | 36717 |

Open those UDP ranges in your provider firewall. SocksIP and UDP Custom use Linux password accounts. SSH is installed as their account foundation and for administration.

## Account management

```bash
guruzudp
guruzudp hysteria1 create alice 30
guruzudp zivpn create secret-password 30
guruzudp ssh create alice 30
guruzudp hysteria1 list
guruzudp zivpn list
guruzudp ssh list
guruzudp status
```

The account commands support renew and delete. An hourly systemd timer removes expired accounts. Account metadata is stored under /etc/frimps-v6. Hysteria 1 and ZiVPN use independent account stores. UDP Custom and SocksIP share the SSH account store.

This installer is for a dedicated VPS. It uses ENG's service and configuration paths, so installing it alongside an existing ENG deployment would cause conflicts.

## Implementation

The protocol backends use ENG's sing-box release, ZiVPN release, UDP Custom binary, SocksIP binary and namespace networking. BadVPN is built from pinned upstream source and UDP Custom's firewall capability is restricted so nftables owns the public port routing.


## Verify an installation

Run `bash tests/smoke.sh` from the checkout as root after installation or reboot. The smoke test checks enabled and active services, all four nftables UDP rules (including the full SocksIP 1195–3999 range), backend listeners, BadVPN, the SocksIP namespace and sing-box configuration. It is a server-side test; client-app authentication and tunneled traffic are separate checks.
