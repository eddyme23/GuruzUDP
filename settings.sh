#!/usr/bin/env bash
# Change the two TLS backends together while account writers are locked.
set -euo pipefail
umask 077
state=/etc/frimps-v6
die() { echo "$*" >&2; exit 1; }
[[ $EUID == 0 ]] || die 'Run as root.'
exec 8>"$state/.hysteria1-accounts.lock" 9>"$state/.zivpn-accounts.lock"
flock -w 30 8 && flock -w 30 9 || die 'Account stores are busy. Try again.'
source "$state/runtime.env"
source "$state/service-options.env"
domain="$(jq -er '.primaryDomain' "$state/routes.json")"
cert="$V6_STORED_CERT_FILE"; key="$V6_STORED_KEY_FILE"
hy_obfs="$V6_HYSTERIA1_OBFS"; zi_obfs="$V6_ZIVPN_OBFS"
action="${1:-}"
case "$action" in
    domain)
        domain="${2:-}"
        [[ $domain =~ ^[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$ ]] || die 'Invalid domain.'
        [[ $# == 2 || $# == 4 ]] || die 'Supply both a certificate and key.'
        if [[ $# == 4 ]]; then cert="$(realpath -e "$3")"; key="$(realpath -e "$4")"; fi
        ;;
    obfs|hysteria-obfs|zivpn-obfs)
        case "$action" in
            obfs) hy_obfs="${2:-}"; zi_obfs="$hy_obfs" ;;
            hysteria-obfs) hy_obfs="${2:-}" ;;
            zivpn-obfs) zi_obfs="${2:-}" ;;
        esac
        [[ $hy_obfs =~ ^[A-Za-z0-9._-]{1,64}$ && $zi_obfs =~ ^[A-Za-z0-9._-]{1,64}$ ]] || die 'Obfuscation must contain 1-64 letters, digits, dots, underscores or hyphens.'
        ;;
    *) die 'Usage: settings.sh {domain HOST [CERT KEY]|obfs VALUE|hysteria-obfs VALUE|zivpn-obfs VALUE}' ;;
esac

cert_matches() { openssl x509 -in "$1" -noout -checkhost "$domain" | grep -Fqx "Hostname $domain does match certificate"; }
work="$(mktemp -d "$state/.settings.XXXXXX")"
new_tls=''
changed=0
files=("$state/routes.json" "$state/runtime.env" "$state/service-options.env" /etc/hysteria1/config.json /etc/zivpn/config.json)
replace() { install -m 600 "$1" "$2.new-$$" && mv -f -- "$2.new-$$" "$2"; }
finish() {
    local result=$? i failed=0
    trap - EXIT
    if (( result != 0 && changed )); then
        echo 'Settings were not applied. Restoring the previous configuration.' >&2
        for i in "${!files[@]}"; do replace "$work/old-$i" "${files[i]}" || failed=1; done
        systemctl restart hysteria1-server zivpn || failed=1
    fi
    if (( result != 0 )) && [[ -n $new_tls ]] && (( !failed )); then rm -rf -- "$new_tls"; fi
    if (( failed )); then echo "Restore incomplete; previous files are in $work" >&2
    else rm -rf -- "$work"; fi
    exit "$result"
}
trap finish EXIT

if [[ $action == domain ]] && ! cert_matches "$cert"; then
    [[ $# == 2 ]] || die 'The supplied certificate does not match the new domain.'
    # A locally self-signed certificate can be reissued. A CA-issued cert
    # must be replaced with a matching certificate and key supplied by the operator.
    subject="$(openssl x509 -in "$cert" -noout -subject -nameopt RFC2253)"
    issuer="$(openssl x509 -in "$cert" -noout -issuer -nameopt RFC2253)"
    [[ ${subject#subject=} == "${issuer#issuer=}" ]] || die 'Provide a trusted certificate and key matching the new domain.'
    openssl verify -no_check_time -check_ss_sig -CAfile "$cert" "$cert" >/dev/null || die 'Existing certificate is not verifiably self-signed.'
    new_tls="$(mktemp -d "$state/tls.XXXXXX")"
    cert="$new_tls/server.crt"; key="$new_tls/server.key"
    openssl req -x509 -newkey rsa:2048 -nodes -days 365 -subj "/CN=$domain" -addext "subjectAltName=DNS:$domain" -keyout "$key" -out "$cert" 2>"$work/cert-generation.log" || { cat "$work/cert-generation.log" >&2; exit 1; }
fi
cert_matches "$cert" || die 'Certificate does not match the configured domain.'
cert_pub="$(openssl x509 -in "$cert" -pubkey -noout)"
key_pub="$(openssl pkey -in "$key" -pubout)"
[[ $cert_pub == "$key_pub" ]] || die 'Certificate/key mismatch.'

for i in "${!files[@]}"; do cp -p -- "${files[i]}" "$work/old-$i"; done
jq --arg domain "$domain" '.primaryDomain = $domain' "${files[0]}" > "$work/new-0"
printf 'V6_STORED_CERT_FILE=%q\nV6_STORED_KEY_FILE=%q\n' "$cert" "$key" > "$work/new-1"
awk '!/^V6_HYSTERIA1_OBFS=|^V6_ZIVPN_OBFS=/' "${files[2]}" > "$work/new-2"
printf 'V6_HYSTERIA1_OBFS=%q\nV6_ZIVPN_OBFS=%q\n' "$hy_obfs" "$zi_obfs" >> "$work/new-2"
jq --arg cert "$cert" --arg key "$key" --arg obfs "$hy_obfs" '.inbounds[0].obfs = $obfs | .inbounds[0].tls.certificate_path = $cert | .inbounds[0].tls.key_path = $key' "${files[3]}" > "$work/new-3"
jq --arg cert "$cert" --arg key "$key" --arg obfs "$zi_obfs" '.cert = $cert | .key = $key | .obfs = $obfs' "${files[4]}" > "$work/new-4"
sing-box check -c "$work/new-3"
changed=1
for i in "${!files[@]}"; do replace "$work/new-$i" "${files[i]}"; done
systemctl restart hysteria1-server zivpn
for attempt in {1..20}; do
    if systemctl is-active --quiet hysteria1-server && systemctl is-active --quiet zivpn &&
        [[ -n $(ss -Hlun 'sport = :36712') && -n $(ss -Hlun 'sport = :5667') ]]; then
        echo 'Settings applied. Update the domain or obfuscation in your client configurations.'
        exit 0
    fi
    sleep 1
done
die 'The TLS backends did not become ready.'
