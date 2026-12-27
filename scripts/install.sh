#!/usr/bin/env bash
# Install or update TinyKeel on an Ubuntu server.
#
#   curl -fsSL https://raw.githubusercontent.com/abdielwilsn/tinykeel/main/scripts/install.sh | sudo bash
#
# Run the same command again to update to the latest release. Options:
#
#   ... | sudo bash -s -- --version v0.2.0   install a specific release
#   ... | sudo bash -s -- --port 9000        panel port for a fresh install (default 8090)
#   sudo bash install.sh ./dist/tinykeel-linux-amd64   install a locally built binary
#
# Your data (/var/lib/tinykeel) and an existing service file are kept on update.
set -euo pipefail

REPO="abdielwilsn/tinykeel"
BIN=/usr/local/bin/tinykeel
DATA=/var/lib/tinykeel
UNIT=/etc/systemd/system/tinykeel.service
LEGACY_DATA=/var/lib/skiff              # TinyKeel was formerly called Skiff
LEGACY_UNIT=/etc/systemd/system/skiff.service
TMP="" # download dir, removed on exit (global so the EXIT trap can see it)
MIGRATED="" # set when data was carried over from an old Skiff install

say()  { printf '\033[1m==>\033[0m %s\n' "$*"; }
fail() { printf 'Error: %s\n' "$*" >&2; exit 1; }

main() {
    local version="${TINYKEEL_VERSION:-latest}" port="${TINYKEEL_PORT:-8090}" local_bin=""
    while [ $# -gt 0 ]; do
        case "$1" in
            --version) version="${2:?--version needs a value, e.g. v0.2.0}"; shift 2 ;;
            --port) port="${2:?--port needs a value}"; shift 2 ;;
            -h|--help) sed -n '2,13p' "$0" 2>/dev/null || true; exit 0 ;;
            *) local_bin="$1"; shift ;;
        esac
    done

    [ "$(id -u)" -eq 0 ] || fail "please run as root (pipe into 'sudo bash')"
    case "$port" in ''|*[!0-9]*) fail "invalid port: $port" ;; esac
    local arch
    case "$(uname -m)" in
        x86_64|amd64) arch=amd64 ;;
        aarch64|arm64) arch=arm64 ;;
        *) fail "unsupported CPU architecture: $(uname -m)" ;;
    esac

    TMP="$(mktemp -d)"
    trap 'rm -rf "$TMP"' EXIT

    if [ -n "$local_bin" ]; then
        [ -f "$local_bin" ] || fail "no such file: $local_bin"
        say "Using local binary $local_bin"
        cp "$local_bin" "$TMP/tinykeel"
    else
        download "$version" "$arch" "$TMP"
    fi
    chmod 0755 "$TMP/tinykeel"
    local new_version
    new_version="$("$TMP/tinykeel" version)" || fail "the downloaded binary doesn't run on this machine"

    local old_version=""
    if [ -x "$BIN" ]; then
        old_version="$("$BIN" version 2>/dev/null || echo unknown)"
    fi
    if [ -n "$old_version" ] && [ "$old_version" = "$new_version" ] && [ -z "$local_bin" ] && [ -z "${TINYKEEL_FORCE:-}" ]; then
        say "TinyKeel $new_version is already installed and up to date."
        exit 0
    fi

    # Atomic replace: a running TinyKeel keeps its old file until it restarts.
    say "Installing TinyKeel $new_version to $BIN"
    install -m 0755 "$TMP/tinykeel" "$BIN.new"
    mv -f "$BIN.new" "$BIN"
    migrate_from_skiff
    install -d -m 0700 "$DATA"

    if [ ! -d /run/systemd/system ]; then
        say "systemd isn't running here, so no service was set up."
        echo "Start TinyKeel yourself with: $BIN serve --addr :$port --data $DATA"
        exit 0
    fi

    if [ ! -f "$UNIT" ]; then
        say "Creating the tinykeel service (port $port)"
        write_unit "$port"
        open_firewall "$port"
    fi
    systemctl daemon-reload
    systemctl enable tinykeel >/dev/null 2>&1
    systemctl restart tinykeel

    local i
    for i in $(seq 1 20); do
        systemctl is-active --quiet tinykeel && break
        sleep 0.5
    done
    systemctl is-active --quiet tinykeel || fail "the service didn't start; see: journalctl -u tinykeel -n 50"
    sleep 1

    echo
    if [ -n "$MIGRATED" ]; then
        say "Migrated from Skiff to TinyKeel $new_version"
        echo "Your sites, databases and login were carried over from the old Skiff panel."
        echo "The previous data is kept at $LEGACY_DATA as a backup. Reload the panel in your browser."
        local mfp
        mfp="$("$BIN" tls-fingerprint --data "$DATA" 2>/dev/null || true)"
        [ -n "$mfp" ] && echo "Panel HTTPS certificate SHA-256: $mfp"
        exit 0
    fi
    if [ -n "$old_version" ]; then
        say "Updated TinyKeel: $old_version -> $new_version"
        echo "Your sites, settings and login are unchanged. Reload the panel in your browser."
        local ufp
        ufp="$("$BIN" tls-fingerprint --data "$DATA" 2>/dev/null || true)"
        if [ -n "$ufp" ]; then
            echo "If you open the panel by IP address, it now uses https:// with a self-signed"
            echo "certificate (SHA-256 $ufp)."
        fi
        exit 0
    fi

    local ip
    ip="$(hostname -I 2>/dev/null | awk '{print $1}')"
    ip="${ip:-<server-ip>}"
    port="$(grep -oE -- '--addr [^ ]*:[0-9]+' "$UNIT" | grep -oE '[0-9]+$' || echo "$port")"
    say "TinyKeel $new_version is running."
    local fp
    fp="$("$BIN" tls-fingerprint --data "$DATA" 2>/dev/null || true)"
    if [ -f "$DATA/setup-token" ]; then
        echo "Finish setup at: https://$ip:$port/setup?token=$(cat "$DATA/setup-token")"
    else
        echo "Open: https://$ip:$port"
    fi
    if [ -n "$fp" ]; then
        echo "The panel uses a self-signed certificate until you give it a domain, so your"
        echo "browser will warn once. Check that the certificate's SHA-256 fingerprint is:"
        echo "  $fp"
    fi
    echo "Or skip the warning with an SSH tunnel: ssh -L $port:localhost:$port root@$ip"
    echo "and open http://localhost:$port instead."
    echo "After setup, give the panel a domain under Settings -> Panel address & HTTPS."
    echo "Update later by running this same command again. Logs: journalctl -u tinykeel -f"
}

download() {
    local version="$1" arch="$2" dir="$3" base
    command -v curl >/dev/null 2>&1 || fail "curl is required"
    command -v sha256sum >/dev/null 2>&1 || fail "sha256sum is required"
    if [ -n "${TINYKEEL_DOWNLOAD_BASE:-}" ]; then
        base="$TINYKEEL_DOWNLOAD_BASE"
    elif [ "$version" = "latest" ]; then
        base="https://github.com/$REPO/releases/latest/download"
    else
        base="https://github.com/$REPO/releases/download/$version"
    fi
    local file="tinykeel-linux-$arch"
    say "Downloading $file ($version)"
    curl -fsSL --retry 4 --retry-all-errors --retry-delay 2 -o "$dir/$file" "$base/$file" || fail "download failed: $base/$file"
    curl -fsSL --retry 4 --retry-all-errors --retry-delay 2 -o "$dir/SHA256SUMS" "$base/SHA256SUMS" || fail "download failed: $base/SHA256SUMS"
    say "Verifying checksum"
    (cd "$dir" && grep " $file\$" SHA256SUMS | sha256sum -c --quiet -) || fail "checksum mismatch for $file; not installing"
    mv "$dir/$file" "$dir/tinykeel"
}

# TinyKeel was formerly called Skiff. If this box still has the old Skiff panel,
# carry its data (database, repos, logs, TLS certificate) over to TinyKeel's data
# directory before the new service starts, so sites, databases and the admin login
# survive the rename instead of the panel coming up as a fresh install. It runs
# only when TinyKeel has no data of its own yet, so it never overwrites a real
# TinyKeel install, and it leaves the old Skiff directory untouched as a backup.
migrate_from_skiff() {
    [ -f "$LEGACY_DATA/skiff.db" ] || return 0
    [ -f "$DATA/tinykeel.db" ] && return 0

    say "Found a previous Skiff install; migrating its data to TinyKeel"

    # Stop the old panel so it frees the port and closes its database cleanly.
    if [ -d /run/systemd/system ] && [ -f "$LEGACY_UNIT" ]; then
        systemctl stop skiff 2>/dev/null || true
        systemctl disable skiff >/dev/null 2>&1 || true
    fi
    pkill -x skiff 2>/dev/null || true
    sleep 1

    # Copy everything across, keeping $LEGACY_DATA as a backup, then rename the
    # database file (and any WAL sidecars) to the name TinyKeel opens.
    install -d -m 0700 "$DATA"
    cp -a "$LEGACY_DATA/." "$DATA/"
    if [ -f "$DATA/skiff.db" ]; then
        mv -f "$DATA/skiff.db" "$DATA/tinykeel.db"
        [ -f "$DATA/skiff.db-wal" ] && mv -f "$DATA/skiff.db-wal" "$DATA/tinykeel.db-wal"
        [ -f "$DATA/skiff.db-shm" ] && mv -f "$DATA/skiff.db-shm" "$DATA/tinykeel.db-shm"
    fi
    MIGRATED=1
    say "Migrated Skiff data into $DATA ($LEGACY_DATA kept as a backup)"
}

write_unit() {
    cat > "$UNIT" <<UNIT
[Unit]
Description=TinyKeel server panel
After=network-online.target
Wants=network-online.target

[Service]
# TinyKeel installs packages and manages Nginx, PHP-FPM and the site user, so it
# runs as root. Sites themselves run as the unprivileged "tinykeel" user.
User=root
ExecStart=$BIN serve --addr :$1 --data $DATA
Restart=on-failure
RestartSec=3
LimitNOFILE=65536

[Install]
WantedBy=multi-user.target
UNIT
}

open_firewall() {
    if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "Status: active"; then
        say "Opening ports $1 (panel), 80 and 443 (sites) in ufw"
        ufw allow "$1/tcp" >/dev/null
        ufw allow 80/tcp >/dev/null
        ufw allow 443/tcp >/dev/null
    fi
}

# Everything runs from here, so a partially downloaded script never executes.
main "$@"
