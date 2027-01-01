#!/usr/bin/env bash
set -euo pipefail
umask 077

[[ $EUID == 0 ]] || { echo 'Run the installer as root.' >&2; exit 1; }

if [[ $# == 0 ]]; then
    if [[ -t 0 ]]; then
        read -r -p 'Enter your VPS domain: ' domain
    elif [[ -t 2 ]]; then
        read -r -p 'Enter your VPS domain: ' domain </dev/tty
    else
        echo 'Enter a domain as the first argument for non-interactive installation.' >&2
        exit 1
    fi
    set -- "$domain"
fi

[[ $# == 1 || $# == 3 ]] || {
    echo 'Usage: install-guruzudp.sh [HOSTNAME [CERT KEY]]' >&2
    exit 1
}
[[ $1 =~ ^[A-Za-z0-9][A-Za-z0-9.-]*$ ]] || {
    echo 'Please enter a valid hostname, for example vpn.example.com.' >&2
    exit 1
}

work_dir="$(mktemp -d)"
trap 'rm -rf -- "$work_dir"' EXIT
curl -fL --retry 3 -o "$work_dir/source.tar.gz" \
    https://codeload.github.com/eddyme23/GuruzUDP/tar.gz/refs/heads/main
tar -xzf "$work_dir/source.tar.gz" -C "$work_dir"
bash "$work_dir/GuruzUDP-main/install.sh" "$@"
