#!/bin/bash
# ============================================================================
# vmbox: hardware profiles -- a sandbox the size and speed of one real machine.
#
# A profile is profiles/<name>.conf, a flat key=value file. `vm new <vm>
# --profile <name>` stores the name in the sandbox's meta, and every launch
# reads it again, so the limits hold for each boot and survive `vm reset`.
#
# Keys (all optional; an absent key keeps the sandbox default):
#   cpu         qemu -cpu model                      default: host
#   smp         qemu -smp value                      default: $VMBOX_SMP
#   mem_mb      guest RAM in MB                      default: $VMBOX_MEM
#   disk_gb     virtual disk size in GiB             default: the base's size
#   disk_bps    disk bytes per second, read + write  default: no limit
#   disk_iops   disk requests per second             default: no limit
#   cpu_quota   CPU budget of the whole VM (systemd CPUQuota=, e.g. 100%)
#   cpu_period  CPUQuotaPeriodSec= for that budget   default: systemd's 100ms
# ============================================================================

# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

VMBOX_PROFILES_DIR="${VMBOX_PROFILES_DIR:-$VMBOX_ROOT/profiles}"

profile_path() { printf '%s/%s.conf' "$VMBOX_PROFILES_DIR" "$1"; }

profile_list() {
    local f names=()
    for f in "$VMBOX_PROFILES_DIR"/*.conf; do
        [[ -e "$f" ]] || continue
        f="${f##*/}"; names+=("${f%.conf}")
    done
    printf '%s' "${names[*]:-none}"
}

# Echoes the name back when it is a profile that exists; dies otherwise.
validate_profile() {
    local profile="${1:-}"
    [[ "$profile" =~ ^[a-zA-Z0-9][a-zA-Z0-9_-]{0,31}$ ]] ||
        die "invalid profile name '$profile'"
    [[ -f "$(profile_path "$profile")" ]] ||
        die "no such profile: '$profile' (have: $(profile_list))"
    printf '%s' "$profile"
}

# profile_get <profile> <key>: fails when the key is absent or empty.
profile_get() {
    local line
    line="$(grep -m1 "^${2}=" "$(profile_path "$1")" 2>/dev/null)" || return 1
    [[ -n "${line#*=}" ]] || return 1
    printf '%s' "${line#*=}"
}

# vm_profile_get <vm> <key>: the key from the sandbox's own profile. Fails for
# a sandbox with no profile, so callers can write `$(... || printf default)`.
vm_profile_get() {
    local profile
    profile="$(meta_get "$1" profile 2>/dev/null)" || return 1
    [[ -n "$profile" ]] || return 1
    profile_get "$profile" "$2"
}

# The extra -drive options that slow the disk to the profile's speed.
profile_drive_opts() {
    local name="$1" bps iops
    bps="$(vm_profile_get "$name" disk_bps)" && printf ',throttling.bps-total=%s' "$bps"
    iops="$(vm_profile_get "$name" disk_iops)" && printf ',throttling.iops-total=%s' "$iops"
    return 0
}

# Fills the named array with the command that wraps qemu in a CPU budget.
# Empty for a sandbox with no cpu_quota: qemu then starts as it always did.
# A user scope, so it needs no root; the host delegates the cpu controller.
profile_cpu_wrap() {
    local name="$1" quota period
    local -n wrapref="$2"
    wrapref=()
    quota="$(vm_profile_get "$name" cpu_quota)" || return 0
    command -v systemd-run >/dev/null ||
        die "profile sets cpu_quota but systemd-run is missing"
    wrapref=(systemd-run --user --scope --quiet --collect -p "CPUQuota=$quota")
    period="$(vm_profile_get "$name" cpu_period)" &&
        wrapref+=(-p "CPUQuotaPeriodSec=$period")
    wrapref+=(--)
    return 0
}
