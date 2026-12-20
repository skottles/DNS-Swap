#!/bin/bash
# DNS Swap — one-time setup (run once, needs sudo).
#
# Creates macOS Network Locations with per-location DNS:
#   DHCP Default  -> no manual DNS (router/DHCP supplies it)
#   Quad9         -> 9.9.9.9, 149.112.112.112
#   Google DNS    -> 8.8.8.8, 8.8.4.4
#   Cloudflare    -> 1.1.1.1, 1.0.0.1
#   AdGuard DNS   -> 94.140.14.14, 94.140.15.15
#   OpenDNS       -> 208.67.222.222, 208.67.220.220
#   DNS4EU        -> 86.54.11.1, 86.54.11.201
#   NextDNS       -> 45.90.28.0, 45.90.30.0
#
# After this, the menu bar app switches between locations WITHOUT sudo.
# Safe to re-run: existing locations are kept and their DNS is (re)applied.
#
# Modes:
#   (default)        Full setup of the built-in profiles above.
#   --sync-custom    Apply only the user's custom profiles saved by the app
#                    (~/Library/Application Support/DNS Swap/custom-profiles.txt),
#                    create/update their locations, and remove any previously
#                    synced location that is no longer in the list.

set -u

SERVICE="Wi-Fi"

if [ "$EUID" -ne 0 ]; then
    echo "DNS Swap setup needs sudo once, to write DNS settings into each location."
    exec sudo bash "$0" "$@"
fi

# --sync-custom: apply the app's saved custom profiles (see header).
sync_custom() {
    local appdir="$HOME/Library/Application Support/DNS Swap"
    local txt="$appdir/custom-profiles.txt"
    local manifest="$appdir/custom-locations.txt"

    if [ ! -f "$txt" ]; then
        echo "No custom profiles file found at $txt — nothing to sync."
        return 0
    fi

    # Remember where we are so we can restore it afterwards.
    local orig
    orig=$(networksetup -getcurrentlocation 2>/dev/null || true)

    local failures=0
    while IFS=$'\t' read -r name servers; do
        [ -z "$name" ] && continue
        # servers: comma-separated list; empty = DHCP (no manual DNS).
        local ips=()
        if [ -n "$servers" ]; then
            IFS=',' read -ra ip_list <<< "$servers"
            for ip in "${ip_list[@]}"; do
                [ -n "$ip" ] && ips+=("$ip")
            done
        fi
        create_location "$name"
        if [ ${#ips[@]} -eq 0 ]; then
            verify_location "$name" || failures=$((failures + 1))
        else
            verify_location "$name" "${ips[@]}" || failures=$((failures + 1))
        fi
    done < "$txt"

    # Remove locations that were synced last time but are no longer in the list.
    if [ -f "$manifest" ]; then
        local current_names
        current_names=$(cut -f1 "$txt")
        while read -r old; do
            [ -z "$old" ] && continue
            if ! printf '%s\n' "$current_names" | grep -qxF "$old"; then
                echo "Removing location no longer in custom list: '$old'"
                networksetup -switchtolocation "DHCP Default" >/dev/null 2>&1 || true
                networksetup -deletelocation "$old" 2>/dev/null \
                    && echo "  ✓ removed '$old'." \
                    || { echo "  ✗ could not remove '$old'"; failures=$((failures + 1)); }
            fi
        done < "$manifest"
    fi

    # Record what we synced, for the next run's cleanup pass.
    cut -f1 "$txt" > "$manifest.tmp" || true
    mv "$manifest.tmp" "$manifest"

    # Restore the original location (fall back to DHCP Default if it's gone),
    # so we never leave the machine parked on a custom profile.
    local restore="${orig:-}"
    if [ -z "$restore" ] || ! networksetup -listlocations | grep -qxF "$restore"; then
        restore="DHCP Default"
    fi
    if networksetup -listlocations | grep -qxF "$restore"; then
        networksetup -switchtolocation "$restore" >/dev/null 2>&1 || true
    fi

    echo ""
    if [ $failures -eq 0 ]; then
        echo "Custom sync complete. Current location: $(networksetup -getcurrentlocation)"
    else
        echo "Custom sync finished with $failures failure(s). Re-run 'sudo bash setup.sh --sync-custom' after fixing."
        exit 1
    fi
}

create_location() {
    local name="$1"
    if networksetup -listlocations | grep -qxF "$name"; then
        echo "Location '$name' already exists."
    else
        networksetup -createlocation "$name" populate >/dev/null \
            || { echo "FAILED to create location '$name'"; exit 1; }
        echo "Created location '$name'."
    fi
}

# Switch to a location and set its DNS. No args = clear (DHCP).
set_location_dns() {
    local loc="$1"
    shift
    networksetup -switchtolocation "$loc" >/dev/null \
        || { echo "FAILED to switch to '$loc'"; exit 1; }
    if [ $# -eq 0 ]; then
        networksetup -setdnsservers "$SERVICE" empty
    else
        networksetup -setdnsservers "$SERVICE" "$@"
    fi
}

# Verify a location's DNS by switching to it and reading back. $1=location, rest=servers (empty = none).
# Returns 0 on match, non-zero otherwise (callers decide whether to abort).
verify_location() {
    local loc="$1"
    shift
    set_location_dns "$loc" "$@"
    local actual expected
    # (sed, not xargs: the "There aren't any..." message contains an apostrophe.)
    actual=$(networksetup -getdnsservers "$SERVICE" 2>/dev/null | tr '\n' ' ' | sed 's/^ *//; s/ *$//')
    # "There aren't any DNS Servers set on Wi-Fi." means no manual DNS.
    if printf '%s\n' "$actual" | grep -q "There aren't any DNS Servers"; then
        actual=""
    fi
    if [ $# -eq 0 ]; then
        expected=""
    else
        expected=$(printf '%s\n' "$@" | tr '\n' ' ' | sed 's/^ *//; s/ *$//')
    fi
    if [ "$actual" = "$expected" ]; then
        echo "  ✓ $loc -> ${actual:-DHCP (no manual DNS)}"
        return 0
    else
        echo "  ✗ $loc -> got '${actual:-none}', expected '${expected:-none}'"
        return 1
    fi
}

# --sync-custom mode: only sync the app's saved custom profiles.
if [ "${1:-}" = "--sync-custom" ]; then
    echo "== DNS Swap: syncing custom profiles =="
    sync_custom
    exit 0
fi

echo "== DNS Swap setup =="

# Remove the retired Pi-hole location (and an old debug location), if present.
if networksetup -listlocations | grep -qxF "Pi-hole"; then
    networksetup -deletelocation "Pi-hole" 2>/dev/null \
        && echo "Removed retired location 'Pi-hole'." || true
fi

if networksetup -listlocations | grep -qxF "DNSSwapTest"; then
    networksetup -deletelocation "DNSSwapTest" 2>/dev/null \
        && echo "Removed leftover location 'DNSSwapTest'." || true
fi

# Remove the retired Mullvad location (replaced by DNS4EU), if present.
if networksetup -listlocations | grep -qxF "Mullvad DNS"; then
    networksetup -deletelocation "Mullvad DNS" 2>/dev/null \
        && echo "Removed retired location 'Mullvad DNS'." || true
fi

# Clear any manually configured DNS from the base config (removes stray overrides).
networksetup -switchtolocation "Automatic" >/dev/null 2>&1 || true
if networksetup -setdnsservers "$SERVICE" empty; then
    echo "Cleared manual DNS on base config ('Automatic')."
fi

create_location "DHCP Default"
verify_location "DHCP Default" || exit 1

create_location "Quad9"
verify_location "Quad9" 9.9.9.9 149.112.112.112 || exit 1

create_location "Google DNS"
verify_location "Google DNS" 8.8.8.8 8.8.4.4 || exit 1

create_location "Cloudflare"
verify_location "Cloudflare" 1.1.1.1 1.0.0.1 || exit 1

create_location "AdGuard DNS"
verify_location "AdGuard DNS" 94.140.14.14 94.140.15.15 || exit 1

create_location "OpenDNS"
verify_location "OpenDNS" 208.67.222.222 208.67.220.220 || exit 1

create_location "DNS4EU"
verify_location "DNS4EU" 86.54.11.1 86.54.11.201 || exit 1

create_location "NextDNS"
verify_location "NextDNS" 45.90.28.0 45.90.30.0 || exit 1

# Leave the machine on DHCP Default.
networksetup -switchtolocation "DHCP Default" >/dev/null \
    || { echo "FAILED to switch to 'DHCP Default'"; exit 1; }

echo ""
echo "Setup complete. Current location: $(networksetup -getcurrentlocation)"
echo "Current Wi-Fi DNS: $(networksetup -getdnsservers "$SERVICE" | tr '\n' ' ' | xargs)"
echo "You can now use the DNS Swap menu bar app — no sudo needed to switch."