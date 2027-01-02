# Shared by owasp.sh, sweep.sh and install.sh of this folder. Sourced, not run.
# shellcheck shell=bash disable=SC2034

OWASP_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly OWASP_HOME
readonly OPENGREP_VERSION=2.3.0
readonly OPENGREP_SHA256=d4bbf1f13eb9d56aca7b4d61a1976fa81008bfe948745852c9d42f93053e9f07
readonly OSV_VERSION=2.8.1
readonly OSV_SHA256=57f5f728d1d2e5fe74c38e9e900d3ce707316b206360cfc3a798eb997d183b1f
# The upstream rules may not be shipped with other software (Commons Clause),
# so they are fetched at this commit and only their file names are kept here.
readonly RULES_URL=https://github.com/opengrep/opengrep-rules
readonly RULES_COMMIT=f1d2b562b414783763fd02a6ed2736eaed622efa

readonly SHARE="${OWASP_SHARE:-${XDG_DATA_HOME:-$HOME/.local/share}/owasp}"
readonly STATE="${XDG_STATE_HOME:-$HOME/.local/state}/owasp"
readonly OPENGREP="$SHARE/opengrep-$OPENGREP_VERSION"
readonly OSV="$SHARE/osv-scanner-$OSV_VERSION"
RULES="$SHARE/rules-$(cat "$OWASP_HOME/rules.txt" - <<<"$RULES_COMMIT" | sha256sum | cut -c1-16)"
readonly RULES

# Changes whenever a rule, the scanner or the filter does: old "clean" marks end.
GATE_ID="$(cat "$OWASP_HOME"/{rules.txt,owasp.sh,custom/*.yaml} - <<<"$RULES_COMMIT $OPENGREP_VERSION" | sha256sum | cut -c1-16)"
readonly GATE_ID

ours() { # REPO: true without a remote, or with one on github.com/kuhyx
    local url
    url="$(git -C "$1" config --get remote.origin.url 2>/dev/null)" || return 0
    [[ "$url" == *github.com[:/]kuhyx/* ]]
}

repo_name() { # REPO: its name on GitHub, else the name of its folder
    local url
    url="$(git -C "$1" config --get remote.origin.url 2>/dev/null)" ||
        url="$(git -C "$1" rev-parse --path-format=absolute --git-common-dir | sed 's#/\.git/*$##')"
    url="${url%/}"
    url="${url%.git}"
    echo "${url##*[/:]}"
}

have_tools() { [[ -x "$OPENGREP" && -x "$OSV" && -d "$RULES" ]] && command -v gitleaks jq >/dev/null; }
