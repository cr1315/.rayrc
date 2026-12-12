#!/usr/bin/env zsh

## install.zsh が張った ~/.netrc の link を外し、install.zsh が退避した ~/.netrc を戻す。
## ~/.netrc が rayrc の link でなければ（ユーザーが置き換えた）、何もしない。
## 退避が無ければ（install 前に ~/.netrc が無かった）、link を外すだけ。
__rayrc_uninstall() {
    __rayrc_module_common_setup

    local link="${HOME}/.netrc"
    [[ -L "${link}" && "$(readlink "${link}")" == "${__rayrc_data_dir}/netrc" ]] || return 0

    rm -f "${link}" || return 8

    local backup
    backup="$(__rayrc_backup_dir)/.netrc" || return 8
    if [[ -e "${backup}" || -L "${backup}" ]]; then
        mv "${backup}" "${link}" || {
            __rayrc_log_warn "failed to restore ${link} from ${backup}"
            return 8
        }
        __rayrc_log_info "restored ${link} from ${backup}"
    fi
}

__rayrc_uninstall
unset -f __rayrc_uninstall
