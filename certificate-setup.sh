#!/usr/bin/env bash
# Source from install.sh. Preserve non-interactive installation defaults.
select_certificate() {
    local domain="$1" selection=1 email token credentials
    if [[ -t 0 || -t 2 ]]; then
        printf '\n══════════════════════════════════════════════════════════════\n'
        printf '                 SELECT CERTIFICATE TYPE\n'
        printf '══════════════════════════════════════════════════════════════\n'
        printf '  [01] Self-signed certificate\n  [02] Cloudflare DNS-01 (Let\x27s Encrypt)\n'
        read -r -p '  ► Select an option [1]: ' selection </dev/tty
        selection="${selection:-1}"
    fi
    case "$selection" in
        1|01)
            cert=/etc/certificates/main.crt; key=/etc/certificates/main.key
            if [[ ! -e $cert && ! -e $key ]]; then
                openssl req -x509 -newkey rsa:2048 -nodes -days 365 \
                    -subj "/CN=$domain" -addext "subjectAltName=DNS:$domain" \
                    -keyout "$key" -out "$cert"
            fi
            printf 'Self-signed certificate selected. Clients must trust the certificate.\n'
            ;;
        2|02)
            read -r -p 'ACME contact email: ' email </dev/tty
            [[ $email =~ ^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$ ]] || { echo 'Invalid contact email.' >&2; return 1; }
            read -r -s -p 'Cloudflare DNS API token: ' token </dev/tty; printf '\n'
            [[ $token =~ ^[A-Za-z0-9_-]{20,128}$ ]] || { echo 'Invalid Cloudflare API token.' >&2; return 1; }
            DEBIAN_FRONTEND=noninteractive apt-get -o Acquire::Retries=3 install -y certbot python3-certbot-dns-cloudflare
            install -d -m 700 /etc/letsencrypt
            credentials=/etc/letsencrypt/guruzudp-cloudflare.ini
            printf 'dns_cloudflare_api_token = %s\n' "$token" > "$credentials"
            chmod 600 "$credentials"
            unset token
            certbot certonly --non-interactive --agree-tos --email "$email" \
                --dns-cloudflare --dns-cloudflare-credentials "$credentials" \
                --dns-cloudflare-propagation-seconds 60 --cert-name "$domain" \
                --renew-with-new-domains -d "$domain"
            cert="/etc/letsencrypt/live/$domain/fullchain.pem"
            key="/etc/letsencrypt/live/$domain/privkey.pem"
            printf 'Cloudflare DNS-01 certificate selected.\n'
            ;;
        *) echo 'Invalid certificate option. Choose 01 or 02.' >&2; return 1 ;;
    esac
    [[ -s $cert && -s $key ]] || { echo 'Certificate or private key missing.' >&2; return 1; }
}
