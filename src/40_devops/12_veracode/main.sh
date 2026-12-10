#!/usr/bin/env bash

## Veracode の OAuth アクセストークン（client credentials）を、決まったパスにキャッシュする。
##   - client id / secret: ~/.netrc（devops/netrc がつなぐ）の machine api.veracode.com の login / password。
##     curl --netrc がそのまま Basic 認証に使う。entry が無ければ、このモジュールは何もしない（関数も定義しない）
##   - キャッシュ: ~/.local/state/veracode/oss.json（XDG_STATE_HOME を見ずに固定。ほかのツールにもこのパスを渡す）
##     中身はトークン API の応答に、失効時刻 exp（epoch 秒 = 取得時刻 + expires_in）を足したもの。0600
##   - vc_token: 失効の 60 秒前までならキャッシュの access_token を出し、過ぎていれば取り直して出す
##     （何度呼んでもよい）。書くときは一時ファイルから mv で差し替える（同時に起動したシェルが書きかけを読まない）
##   - vc <url> [curl の引数...]: vc_token のトークンを Bearer に付けて curl する
##   - シェルの起動のたびに vc_token を 1 回呼ぶ（失効していなければ API には行かない）
## 順序: devops/netrc の main（~/.netrc の作り直し）より後に読む（.claude/rules/bash.md の C9）
## 同じ本文が main.zsh にもある。
command -v curl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1 || { return; }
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
