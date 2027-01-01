# GuruzUDP

Standalone Hysteria 1, ZiVPN, UDP Custom and SocksIP installer derived from ENG (d9099ab).

## Install on a fresh Linux VPS (amd64)

The installer accepts Debian 12/13 and Ubuntu 20.04, 22.04, 24.04 and 26.04 LTS. Ubuntu 24.04 LTS is recommended for a new standalone VPS. Ubuntu 26.04 LTS also passed the Docker installation and server checks below.

Run as root with an IPv4 address and a hostname pointing to the VPS:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/eddyme23/GuruzUDP/main/install-guruzudp.sh)
```

The command prompts for your domain during installation. For unattended installation, append your hostname to the command.

The installer generates a self-signed TLS certificate for Hysteria 1 and ZiVPN. Configure clients to trust that certificate, or use an existing trusted certificate and matching key:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/eddyme23/GuruzUDP/main/install-guruzudp.sh) vpn.example.com /path/fullchain.pem /path/privkey.pem
```

The initial shared Hysteria 1 and ZiVPN password is generated automatically and displayed during first installation. Set GURUZ_PASSWORD and GURUZ_OBFS before the first installation to supply your own credentials. Keep any output containing credentials private.

## Ports

| Protocol | Public UDP ports | Backend |
| --- | --- | --- |
| SocksIP | 1195-3999 | 169.254.240.2 (same port) |
| ZiVPN | 6000-19999 | 5667 |
| Hysteria 1 | 20000-50000 | 36712 |
| UDP Custom | 50001-65535 | 36717 |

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


## Docker installation verification

Fresh amd64 systemd containers were installed using the repository installer on all six supported releases. Each container was restarted and checked again.

| OS | Fresh installation | All four backends and UDP routing | Hysteria 1 authenticated HTTP | Restart |
| --- | --- | --- | --- | --- |
| Debian 12 | Pass | Pass | Pass | Pass |
| Debian 13 | Pass | Pass | Pass | Pass |
| Ubuntu 20.04 | Pass | Pass | Pass | Pass |
| Ubuntu 22.04 | Pass | Pass | Pass | Pass |
| Ubuntu 24.04 | Pass | Pass | Pass | Pass |
| Ubuntu 26.04 | Pass | Pass | Pass | Pass |

Packets sent from a separate Docker client reached the intended backend at every public range boundary; SocksIP ports 1195, 1707 and 3999 reached its isolated namespace. Hysteria 1 carried authenticated HTTP on public UDP 20000, 35000 and 50000 before and after restart. SSH password login for the shared Linux accounts and outbound HTTPS from the SocksIP namespace also passed. ZiVPN and Hysteria 1 account creation, renewal and deletion were exercised.

ZiVPN, UDP Custom and SocksIP were verified at the service, account configuration, listener and UDP forwarding levels. Authenticated traffic through their mobile client implementations remains to be tested. Docker shares the host kernel; VPS kernel and provider firewall behavior require a live VPS test.
