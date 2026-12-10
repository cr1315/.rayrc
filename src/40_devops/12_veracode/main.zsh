#!/usr/bin/env zsh

## Veracode の OAuth アクセストークンを ~/.local/state/veracode/oss.json にキャッシュする（仕様は main.sh）
## 同じ本文が main.sh にもある。
(( ${+commands[curl]} && ${+commands[jq]} )) || { return; }
grep -Eqs '(^|[[:space:]])machine[[:space:]]+api\.veracode\.com([[:space:]]|$)' "${HOME}/.netrc" || { return; }

vc_token() {
    local cache="${HOME}/.local/state/veracode/oss.json"
    local tmp="${cache}.tmp.$$"
    local now exp
    now="$(date +%s)"

    exp="$(jq -r '.exp' "${cache}" 2>/dev/null)"
    [[ "${exp}" =~ ^[0-9]+$ ]] || exp=0
    if (( exp > now + 60 )); then
        jq -er '.access_token' "${cache}" && return 0
    fi

    (
        umask 077
        set -o pipefail
        mkdir -p "${cache%/*}" &&
        curl -sS --fail --netrc --connect-timeout 3 --max-time 10 \
            -d grant_type=client_credentials \
            https://api.veracode.com/api/authn/v2/oauth2/token |
        jq -e --argjson now "${now}" \
            'select(.access_token | type == "string") | . + {exp: ($now + (.expires_in // 0))}' \
            >"${tmp}" &&
        mv -f "${tmp}" "${cache}"
    ) || {
        rm -f "${tmp}"
        return 1
    }
    jq -er '.access_token' "${cache}"
}

vc() {
    local url="$1"
    shift
    local token
    token="$(vc_token)" || return 1
    curl -sS --fail --oauth2-bearer "${token}" "$@" "${url}"
}

__rayrc_main() {
    __rayrc_module_common_setup

    vc_token >/dev/null || __rayrc_log_warn "failed to get a Veracode access token (vc_token)"
}

__rayrc_main
unset -f __rayrc_main
