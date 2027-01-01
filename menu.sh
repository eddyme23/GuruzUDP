#!/usr/bin/env bash
set -uo pipefail
state=/etc/frimps-v6
command_path=/usr/local/bin/guruzudp
services=(hysteria1-server zivpn frimps-udp-custom frimps-socksip)
labels=('Hysteria 1' 'ZiVPN' 'UDP Custom' 'SocksIP')
ranges=('20000-50000' '6000-19999' '50001-65535' '1195-3999')
dependencies=(frimps-v6-udp-routing frimps-badvpn frimps-socksip-network)

if [[ -t 1 && ${TERM:-dumb} != dumb ]]; then
    cyan=$'\033[1;36m'; green=$'\033[1;32m'; red=$'\033[1;31m'; yellow=$'\033[1;33m'; reset=$'\033[0m'
else
    cyan= green= red= yellow= reset=
fi

line() { printf '%b══════════════════════════════════════════════════════════════════%b\n' "$cyan" "$reset"; }
title() { line; printf '  %b%s%b\n' "$yellow" "$1" "$reset"; line; }
item() { printf '  [%b%02d%b] %s\n' "$yellow" "$1" "$reset" "$2"; }
pause() { printf '\n'; read -r -p 'Press Enter to continue... ' _; }
choice() {
    local value
    read -r -p '  ► Option: ' value || return 1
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
            printf '%bOFFLINE%b' "$red" "$reset"; return
        fi
    done
    printf '%bONLINE%b' "$green" "$reset"
}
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
    local index
    printf '  %-16s %-20s %s\n' 'Protocol' 'Public UDP ports' 'Status'
    for index in "${!services[@]}"; do
        printf '  %-16s %-20s %s\n' "${labels[index]}" "${ranges[index]}" "$(protocol_status "${services[index]}")"
    done
}
show_system() {
    local os ram disk
    os="$(source /etc/os-release; printf '%s' "$PRETTY_NAME")"
    ram="$(free -m | awk '/^Mem:/{printf "%s / %s MiB (%.1f%%)",$3,$2,100*$3/$2}')"
    disk="$(df -h / | awk 'NR==2{printf "%s / %s (%s)",$3,$2,$5}')"
    printf '  OS:       %s\n' "$os"
    printf '  IP:       %-18s Domain: %s\n' "$(server_ip)" "$(primary_domain 2>/dev/null || echo Unconfigured)"
    printf '  Arch:     %-18s Cores:  %s\n' "$(uname -m)" "$(nproc)"
    printf '  Time:     %s UTC\n' "$(date -u '+%Y-%m-%d %H:%M')"
    printf '  Uptime:   %s\n' "$(uptime -p)"
    printf '  RAM:      %s\n' "$ram"
    printf '  CPU:      %-18s Disk: %s\n' "$(cpu_usage)" "$disk"
}
dashboard() {
    screen; title '>>>  GURUZ ★ UDP MANAGER  <<<'
    show_system; line; show_ports; line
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
    item 0 Exit
    line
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
        9) screen; title 'SYSTEM INFORMATION'; show_system; pause || break ;;
        0) break ;;
        *) echo 'Invalid option.'; pause || break ;;
    esac
done
