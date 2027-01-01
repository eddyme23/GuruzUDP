#!/usr/bin/env bash
set -uo pipefail
state=/etc/frimps-v6
command_path=/usr/local/bin/guruzudp
services=(hysteria1-server zivpn frimps-udp-custom frimps-socksip)
labels=('Hysteria 1' 'ZiVPN' 'UDP Custom' 'SocksIP')
ranges=('20000-50000' '6000-19999' '50001-65535' '1195-3999')
dependencies=(frimps-v6-udp-routing frimps-badvpn frimps-socksip-network)

if [[ -t 1 && ${TERM:-dumb} != dumb ]]; then
    cyan=$'\033[1;36m'; green=$'\033[1;32m'; red=$'\033[1;31m'; yellow=$'\033[1;33m'; white=$'\033[1;37m'; bold=$'\033[1m'; reset=$'\033[0m'
else
    cyan= green= red= yellow= white= bold= reset=
fi

line() { printf '%b══════════════════════════════════════════════════════════════════════════════%b\n' "$cyan" "$reset"; }
title() { line; printf '                 %b%s%b\n' "$bold" "$1" "$reset"; line; }
item() { printf '  [%b%02d%b] %s\n' "$yellow" "$1" "$reset" "$2"; }
pause() { printf '\n'; read -r -p 'Press Enter to continue... ' _; }
choice() {
    local value
    read -r -p '  ► Select an option: ' value || return 1
    if [[ $value =~ ^[0-9]{1,2}$ ]]; then printf -v "$1" '%d' "$((10#$value))"
    else printf -v "$1" '%s' invalid; fi
}
screen() { [[ ! -t 1 || ${TERM:-dumb} == dumb ]] || clear; }
primary_domain() { jq -er '.primaryDomain' "$state/routes.json"; }
protocol_status() {
    local required=(frimps-v6-udp-routing "$1")
    case "$1" in
        frimps-udp-custom) required+=(frimps-badvpn) ;;
        frimps-socksip) required+=(frimps-socksip-network) ;;
    esac
    local service
    for service in "${required[@]}"; do
        if ! systemctl is-active --quiet "$service"; then
            printf 'OFFLINE'; return
        fi
    done
    printf 'ONLINE'
}
status_color() { if [[ $1 == ONLINE ]]; then printf '%s' "$green"; else printf '%s' "$red"; fi; }
server_ip() {
    local address
    address="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<NF;i++)if($i=="src"){print $(i+1);exit}}')"
    printf '%s' "${address:-Unavailable}"
}
cpu_usage() {
    local first_total first_idle second_total second_idle
    read -r first_total first_idle < <(awk '/^cpu / {t=0;for(i=2;i<=9;i++)t+=$i;print t,$5+$6;exit}' /proc/stat)
    sleep 0.2
    read -r second_total second_idle < <(awk '/^cpu / {t=0;for(i=2;i<=9;i++)t+=$i;print t,$5+$6;exit}' /proc/stat)
    awk -v a="$first_total" -v b="$second_total" -v i="$first_idle" -v j="$second_idle" 'BEGIN {if(b>a)printf "%.1f%%",100*(1-(j-i)/(b-a));else print "Unavailable"}'
}
show_ports() {
    local left right left_status right_status
    printf '%b------------------------------- PROTOCOL PORTS -------------------------------%b\n' "$red" "$reset"
    for left in 0 2; do
        right=$((left+1))
        left_status="$(protocol_status "${services[left]}")"
        right_status="$(protocol_status "${services[right]}")"
        printf '  %b• %-12s%b %b%-11s%b %b%-7s%b   %b• %-12s%b %b%-11s%b %b%-7s%b\n' \
            "$white" "${labels[left]}:" "$reset" "$green" "${ranges[left]}" "$reset" "$(status_color "$left_status")" "$left_status" "$reset" \
            "$white" "${labels[right]}:" "$reset" "$green" "${ranges[right]}" "$reset" "$(status_color "$right_status")" "$right_status" "$reset"
    done
    printf '  All protocol ports use UDP.\n'
}
show_system() {
    local os overall=ONLINE service
    os="$(source /etc/os-release; printf '%s %s' "${ID^^}" "$VERSION_ID")"
    for service in "${services[@]}"; do
        if [[ $(protocol_status "$service") != ONLINE ]]; then overall=OFFLINE; break; fi
    done
    printf '  %b%-7s%b %-18s  %b%-6s%b %-12s  %b%-7s%b %s\n' "$white" 'OS:' "$reset" "$os" "$white" 'Arch:' "$reset" "$(uname -m)" "$white" 'Cores:' "$reset" "$(nproc)"
    printf '  %b%-7s%b %-18s  %b%-6s%b %-12s  %b%-7s%b %b%s%b\n' "$white" 'IP:' "$reset" "$(server_ip)" "$white" 'Time:' "$reset" "$(date -u '+%H:%M GMT')" "$white" 'Status:' "$reset" "$(status_color "$overall")" "$overall" "$reset"
    printf '  %bDomain:%b %s\n' "$white" "$reset" "$(primary_domain 2>/dev/null || echo Unconfigured)"
    printf '  %bUptime:%b %s\n' "$white" "$reset" "$(uptime -p)"
}
show_resources() {
    local ram buffer disk
    ram="$(free -m | awk '/^Mem:/{printf "%.1f%%",100*$3/$2}')"
    buffer="$(free -m | awk '/^Mem:/{printf "%sM",$6}')"
    disk="$(df -h / | awk 'NR==2{printf "%s / %s (%s)",$3,$2,$5}')"
    printf '%b------------------------------ SYSTEM RESOURCES ------------------------------%b\n' "$red" "$reset"
    printf '  %bRAM Used:%b  %-15s  %bCPU Used:%b  %-13s  %bBuffer:%b  %s\n' "$white" "$reset" "$ram" "$white" "$reset" "$(cpu_usage)" "$white" "$reset" "$buffer"
    printf '  %bDisk Used:%b %s\n' "$white" "$reset" "$disk"
}
dashboard() {
    screen; line
    printf '              %b>>>>  🐉  GURUZ  ★  UDP SCRIPT  🐉  <<<<%b\n' "$yellow" "$reset"
    line; show_system; show_ports; show_resources; line; echo
}

select_account() {
    local protocol="$1" key="$2" selected count index rows
    local -a names=() expiries=()
    if [[ $protocol == ssh ]]; then
        rows="$(jq -c '[.[] | select((.accountType // "password") == "password")]' "$state/ssh-users.json" 2>/dev/null)" || rows='[]'
    else
        rows="$(jq -c '.' "$state/$protocol-users.json")" || return 1
    fi
    mapfile -t names < <(jq -r --arg key "$key" '.[] | .[$key]' <<<"$rows")
    mapfile -t expiries < <(jq -r '.[].expiresAt' <<<"$rows")
    count="${#names[@]}"
    if (( count == 0 )); then echo 'No accounts available.'; return 1; fi
    for index in "${!names[@]}"; do item "$((index+1))" "${names[index]} | Expires ${expiries[index]:-Unknown}"; done
    item 0 Back
    read -r -p '  Select account: ' selected || return 1
    [[ $selected =~ ^[0-9]{1,6}$ ]] || { echo 'Invalid selection.'; return 1; }
    selected=$((10#$selected))
    ((selected > 0 && selected <= count)) || return 1
    account="${names[selected-1]}"
}

create_account() {
    local protocol="$1" name days password
    if [[ $protocol == zivpn ]]; then
        read -r -p 'ZiVPN password (blank = generate): ' name || return 1
        [[ -n $name ]] || name="$(openssl rand -hex 12)"
        read -r -p 'Validity (days): ' days || return 1
        "$command_path" zivpn create "$name" "$days"
    else
        read -r -p 'Username: ' name || return 1
        read -r -p 'Validity (days): ' days || return 1
        if [[ $protocol == hysteria1 ]]; then
            read -r -p 'Password (blank = generate): ' password || return 1
            "$command_path" hysteria1 create "$name" "$days" "$password"
        else "$command_path" ssh create "$name" "$days"; fi
    fi
}

accounts_menu() {
    local protocol="$1" heading="$2" key=name option account days confirm
    [[ $protocol != zivpn ]] || key=password
    while true; do
        screen; title "$heading ACCOUNT MANAGEMENT"
        item 1 'Create account'; item 2 'Renew account'; item 3 'Delete account'; item 4 'List accounts'; item 0 Back
        choice option || return
        case "$option" in
            1) create_account "$protocol"; pause || return ;;
            2) if select_account "$protocol" "$key"; then
                   read -r -p 'Additional validity (days): ' days || return
                   "$command_path" "$protocol" renew "$account" "$days"
               fi; pause || return ;;
            3) if select_account "$protocol" "$key"; then
                   read -r -p "Delete $account? [y/N]: " confirm || return
                   if [[ $confirm =~ ^[Yy]$ ]]; then "$command_path" "$protocol" delete "$account"; else echo 'Cancelled.'; fi
               fi; pause || return ;;
            4) "$command_path" "$protocol" list; pause || return ;;
            0) return ;;
            *) echo 'Invalid option.'; pause || return ;;
        esac
    done
}

restart_menu() {
    local option index confirm
    while true; do
        screen; title 'RESTART SERVICES'
        for index in "${!labels[@]}"; do item "$((index+1))" "${labels[index]}"; done
        item 5 'Restart all UDP services'; item 0 Back
        choice option || return
        case "$option" in
            1|2|3|4|5)
                read -r -p 'Restart selected service(s)? [y/N]: ' confirm || return
                if [[ $confirm =~ ^[Yy]$ ]]; then
                    if [[ $option == 5 ]]; then systemctl restart "${dependencies[@]}" "${services[@]}"
                    else systemctl restart "${services[option-1]}"; fi
                    show_ports
                else echo 'Cancelled.'; fi
                pause || return ;;
            0) return ;;
            *) echo 'Invalid option.'; pause || return ;;
        esac
    done
}

logs_menu() {
    local option index
    while true; do
        screen; title 'SERVICE LOGS (LAST 50 LINES)'
        for index in "${!labels[@]}"; do item "$((index+1))" "${labels[index]}"; done
        item 5 'UDP routing and BadVPN'; item 0 Back
        choice option || return
        case "$option" in
            1|2|3|4) journalctl --no-pager -n 50 -u "${services[option-1]}"; pause || return ;;
            5) journalctl --no-pager -n 50 -u frimps-v6-udp-routing -u frimps-badvpn -u frimps-socksip-network; pause || return ;;
            0) return ;;
            *) echo 'Invalid option.'; pause || return ;;
        esac
    done
}

certificate_details() {
    local cert
    [[ -r "$state/runtime.env" ]] || { echo 'Certificate is not configured.'; return 1; }
    source "$state/runtime.env"
    cert="${V6_STORED_CERT_FILE:-}"
    printf '  Domain: %s\n  Certificate: %s\n' "$(primary_domain)" "$cert"
    openssl x509 -in "$cert" -noout -subject -issuer -dates -fingerprint -sha256
}

update_script() {
    local confirm domain temp
    read -r -p 'Update GuruzUDP from GitHub? Services will restart. [y/N]: ' confirm || return 1
    [[ $confirm =~ ^[Yy]$ ]] || { echo 'Cancelled.'; return 1; }
    domain="$(primary_domain)" || return 1
    temp="$(mktemp)" || return 1
    if curl -fsSL --retry 3 -o "$temp" https://raw.githubusercontent.com/eddyme23/GuruzUDP/main/install-guruzudp.sh &&
        bash "$temp" "$domain"; then
        rm -f "$temp"
        echo 'Update completed.'
        pause || return 0
        exec "$command_path"
    fi
    rm -f "$temp"
    echo 'Update failed. See the error above.'
    return 1
}

monitor_connections() {
    local addresses flows
    title 'ACTIVE CONNECTIONS'
    printf '  UDP flows observed by the kernel (including unauthenticated traffic)\n\n'
    if command -v conntrack >/dev/null; then
        addresses="$(ip -o -4 addr show scope global | awk '{split($4,a,"/");print a[1]}')"
        printf '  %-15s %-23s %-12s %s\n' 'Protocol' 'Client endpoint' 'Public port' 'Reply seen'
        if ! flows="$(conntrack -L -p udp 2>/dev/null)"; then
            echo '  Kernel connection tracking is unavailable.'
            flows=''
        fi
        awk -v local_ips="$addresses" '
            BEGIN {n=split(local_ips,ips); for(i=1;i<=n;i++)local[ips[i]]=1}
            {src=dst=sport=dport=""; for(i=1;i<=NF;i++){
                if(src=="" && $i~/^src=/)src=substr($i,5);
                if(dst=="" && $i~/^dst=/)dst=substr($i,5);
                if(sport=="" && $i~/^sport=/)sport=substr($i,7);
                if(dport=="" && $i~/^dport=/)dport=substr($i,7)
            }
            if(!local[dst])next;
            p=dport+0; label="";
            if(p>=1195 && p<=3999)label="SocksIP";
            else if(p>=6000 && p<=19999)label="ZiVPN";
            else if(p>=20000 && p<=50000)label="Hysteria 1";
            else if(p>=50001 && p<=65535)label="UDP Custom";
            if(label!=""){printf "  %-15s %-23s %-12s %s\n",label,src ":" sport,dport,($0~/\[UNREPLIED\]/?"No":"Yes");count++}}
            END {if(!count)print "  No matching UDP flows observed."}' <<<"$flows"
    else
        echo '  Install conntrack to display UDP flows (apt install conntrack).'
    fi
    printf '\n  Active TCP/UDP sockets (host)\n'
    ss -Hntup 2>/dev/null | awk '$5 !~ /127\.0\.0\.1|\[::1\]/'
    printf '\n  Active TCP/UDP sockets (SocksIP namespace)\n'
    ip netns exec frimps-socksip ss -Hntup 2>/dev/null || echo '  SocksIP namespace unavailable.'
}

settings_menu() {
    local option domain cert key obfs confirm
    while true; do
        screen; title 'DOMAIN / OBFUSCATION SETTINGS'
        printf '  Domain: %s\n' "$(primary_domain)"
        if [[ -r $state/service-options.env ]]; then
            source "$state/service-options.env"
            printf '  Hysteria 1 Obfs: %s\n  ZiVPN Obfs:      %s\n' "$V6_HYSTERIA1_OBFS" "$V6_ZIVPN_OBFS"
        fi
        item 1 'Change primary domain'
        item 2 'Change shared Hysteria 1 / ZiVPN obfuscation'
        item 3 'Change Hysteria 1 obfuscation only'
        item 4 'Change ZiVPN obfuscation only'
        item 0 Back
        choice option || return
        case "$option" in
            1)
                read -r -p 'New domain: ' domain || return
                read -r -p 'Matching certificate path (blank = reuse/reissue self-signed): ' cert || return
                if [[ -n $cert ]]; then read -r -p 'Matching private key path: ' key || return; fi
                read -r -p 'Apply domain change and restart TLS services? [y/N]: ' confirm || return
                if [[ $confirm =~ ^[Yy]$ ]]; then
                    if [[ -n $cert ]]; then bash /usr/local/lib/guruzudp/settings.sh domain "$domain" "$cert" "$key"
                    else bash /usr/local/lib/guruzudp/settings.sh domain "$domain"; fi
                else echo 'Cancelled.'; fi
                pause || return ;;
            2|3|4)
                read -r -p 'New obfuscation: ' obfs || return
                read -r -p 'Apply obfuscation and restart TLS services? [y/N]: ' confirm || return
                if [[ $confirm =~ ^[Yy]$ ]]; then
                    case "$option" in
                        2) bash /usr/local/lib/guruzudp/settings.sh obfs "$obfs" ;;
                        3) bash /usr/local/lib/guruzudp/settings.sh hysteria-obfs "$obfs" ;;
                        4) bash /usr/local/lib/guruzudp/settings.sh zivpn-obfs "$obfs" ;;
                    esac
                else echo 'Cancelled.'; fi
                pause || return ;;
            0) return ;;
            *) echo 'Invalid option.'; pause || return ;;
        esac
    done
}

reboot_server() {
    local confirm
    read -r -p 'Reboot server now? All connections will disconnect. [y/N]: ' confirm || return
    if [[ $confirm =~ ^[Yy]$ ]]; then systemctl reboot
    else echo 'Cancelled.'; fi
}

while true; do
    dashboard
    item 1 'Hysteria 1 Account Management'
    item 2 'ZiVPN Account Management'
    item 3 'UDP Custom & SocksIP Accounts'
    item 4 'Port Information'
    item 5 'Restart Services'
    item 6 'Service Logs'
    item 7 'Certificate Details'
    item 8 'Update Script'
    item 9 'System Information'
    item 10 'Monitor Active Connections'
    item 11 'Advanced Settings (domain / obfuscation)'
    item 12 'Reboot Server'
    printf '  [%b00%b] %bExit%b\n\n' "$red" "$reset" "$bold" "$reset"
    choice option || break
    case "$option" in
        1) accounts_menu hysteria1 'HYSTERIA 1' ;;
        2) accounts_menu zivpn ZIVPN ;;
        3) accounts_menu ssh 'UDP CUSTOM & SOCKSIP' ;;
        4) screen; title 'PUBLIC UDP PORTS'; show_ports; nft list table ip frimps_v6_udp; pause || break ;;
        5) restart_menu ;;
        6) logs_menu ;;
        7) screen; title 'CERTIFICATE DETAILS'; certificate_details; pause || break ;;
        8) update_script; pause || break ;;
        9) screen; title 'SYSTEM INFORMATION'; show_system; show_resources; line; pause || break ;;
        10) screen; monitor_connections; pause || break ;;
        11) settings_menu ;;
        12) reboot_server; pause || break ;;
        0) break ;;
        *) echo 'Invalid option.'; pause || break ;;
    esac
done
