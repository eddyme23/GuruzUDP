# GuruzUDP
Ubuntu 24.04 LTS is recommended for a new standalone VPS.

| OS | Fresh installation | All four backends and UDP routing | Hysteria 1 authenticated HTTP | Restart |
| --- | --- | --- | --- | --- |
| Debian 12 | Pass | Pass | Pass | Pass |
| Debian 13 | Pass | Pass | Pass | Pass |
| Ubuntu 20.04 | Pass | Pass | Pass | Pass |
| Ubuntu 22.04 | Pass | Pass | Pass | Pass |
| Ubuntu 24.04 | Pass | Pass | Pass | Pass |
| Ubuntu 26.04 | Pass | Pass | Pass | Pass |

## How To Install
Run as root with an IPv4 address and a hostname pointing to the VPS:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/eddyme23/GuruzUDP/main/install-guruzudp.sh)
```

On first installation, enter your VPS domain and select either a self-signed certificate (01) or a publicly trusted Let's Encrypt certificate using Cloudflare DNS-01 (02). Cloudflare requires your ACME contact email and a DNS API token authorized to edit the domain's DNS zone. Certificate renewal uses the Certbot timer and a deploy hook that restarts Hysteria 1 and ZiVPN when their certificate changes. The existing certificate is reused on script updates.

For unattended installation, run the installer with a hostname and without a terminal; the default is a self-signed certificate. Existing certificate and key paths can also be supplied as the second and third arguments.
The initial shared Hysteria 1 and ZiVPN password is generated automatically and displayed during first installation. Set GURUZ_PASSWORD and GURUZ_OBFS before the first installation to supply your own credentials. Keep any output containing credentials private.

## Ports

| Protocol | Public UDP ports | Backend |
| --- | --- | --- |
| SocksIP | 1195-3999 | 169.254.240.2 (same port) |
| ZiVPN | 6000-19999 | 5667 |
| Hysteria 1 | 20000-50000 | 36712 |
| UDP Custom | 50001-65535 | 36717 |



