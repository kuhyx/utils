#!/usr/bin/env bats
# ============================================================================
# vmbox: hardware profiles (lib/profile.sh). Host-side only: no VM is booted.
# ============================================================================

load test_helper

_load_profile() {
    export VMBOX_PROFILES_DIR="$VMBOX_TEST_HOME/profiles"
    install -d "$VMBOX_PROFILES_DIR"
    printf '%s\n' '# a note' 'cpu=Skylake-Client-v4' 'smp=4,sockets=1,cores=2,threads=2' \
        'mem_mb=7936' 'disk_gb=238' 'disk_bps=1000' 'disk_iops=50' \
        'cpu_quota=100%' 'cpu_period=10ms' 'empty=' > "$VMBOX_PROFILES_DIR/lap.conf"
    printf '%s\n' 'mem_mb=2048' > "$VMBOX_PROFILES_DIR/small.conf"
    source "$REPO_ROOT/lib/profile.sh"
}

@test "the shipped yoga11e profile is 2 cores x 2 threads with no host CPU passthrough" {
    source "$REPO_ROOT/lib/profile.sh"
    [ "$(profile_get yoga11e smp)" = "4,sockets=1,cores=2,threads=2" ]
    [ "$(profile_get yoga11e cpu)" != "host" ]
    [ "$(profile_get yoga11e disk_gb)" = "238" ]
}

@test "profile_get reads a key and keeps commas and '=' in the value" {
    _load_profile
    [ "$(profile_get lap smp)" = "4,sockets=1,cores=2,threads=2" ]
}

@test "profile_get fails for an absent key and for an empty one" {
    _load_profile
    run profile_get lap nosuch
    [ "$status" -ne 0 ]
    run profile_get lap empty
    [ "$status" -ne 0 ]
}

@test "validate_profile refuses an unknown name and a path" {
    _load_profile
    run validate_profile nosuch
    [ "$status" -ne 0 ]
    [[ "$output" == *"no such profile"* ]]
    run validate_profile ../lap
    [ "$status" -ne 0 ]
}

@test "vm_profile_get fails for a sandbox with no profile" {
    _load_profile
    _fake_vm plain
    meta_set plain index 1
    run vm_profile_get plain mem_mb
    [ "$status" -ne 0 ]
}

@test "vm_profile_get reads through the sandbox's stored profile" {
    _load_profile
    _fake_vm box
    meta_set box profile lap
    [ "$(vm_profile_get box mem_mb)" = "7936" ]
}

@test "profile_drive_opts throttles only when the profile says so" {
    _load_profile
    _fake_vm box; meta_set box profile lap
    _fake_vm tiny; meta_set tiny profile small
    [ "$(profile_drive_opts box)" = ",throttling.bps-total=1000,throttling.iops-total=50" ]
    [ -z "$(profile_drive_opts tiny)" ]
}

@test "vm_drive_arg lets the guest give blocks back, with and without a profile" {
    _load_profile
    source "$REPO_ROOT/lib/launch.sh"
    _fake_vm box; meta_set box profile lap
    _fake_vm plain
    [[ "$(vm_drive_arg plain)" == *"/plain/"*",discard=unmap,detect-zeroes=unmap" ]]
    [[ "$(vm_drive_arg box)" == *",detect-zeroes=unmap,throttling.bps-total=1000,throttling.iops-total=50" ]]
}

@test "profile_cpu_wrap builds a user scope with the quota and the period" {
    _load_profile
    _fake_vm box; meta_set box profile lap
    local -a wrap=()
    profile_cpu_wrap box wrap
    [[ "${wrap[*]}" == "systemd-run --user --scope "*"-p CPUQuota=100% -p CPUQuotaPeriodSec=10ms --" ]]
}

@test "profile_cpu_wrap is empty with no cpu_quota, so qemu starts unwrapped" {
    _load_profile
    _fake_vm tiny; meta_set tiny profile small
    local -a wrap=(stale)
    profile_cpu_wrap tiny wrap
    [ "${#wrap[@]}" -eq 0 ]
}
