#!/usr/bin/env bash

## main.sh がキャッシュしたアクセストークン（rayrc の外に置く認証情報）を消す
__rayrc_uninstall() {
    local cache="${HOME}/.local/state/veracode/oss.json"
    rm -f "${cache}" || return 8
    rmdir "${cache%/*}" 2>/dev/null
    return 0
}

__rayrc_uninstall
unset -f __rayrc_uninstall
