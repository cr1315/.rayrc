#!/usr/bin/env zsh

## ~/.netrc を、データプレーンの netrc（${__rayrc_data_dir}/netrc）への symlink にする。
## このファイルは ~/.ssh 以下の *.netrc をつないだもので、main.zsh がシェルの起動のたびに作り直す（netrc.zsh）。
## ここでは最初の 1 回を作り、link を張るだけ:
##   - ~/.ssh が git repo なら、先に同期で fast-forward する（__rayrc_netrc_pull。失敗しても、今の ~/.ssh で続ける）
##   - つないだ結果が空なら（*.netrc が無い、fd が無いなど）、~/.netrc には触れない（今の ~/.netrc を空で置き換えない）
##   - 既に link を張ってあれば、何もしない
##   - それ以外の ~/.netrc（ファイルでも、別の場所への symlink でも）は ~/.local/rayrc/backup/<data path>/.netrc へ移す。
##     uninstall.zsh がそこから戻す。そこに既にあれば（前回退避した後、戻さずに置き換えた場合）、日時を付けた名前で退避する
## 元の ~/.netrc の中身は、結合に含めない（今のところ）。
__rayrc_install() {
    __rayrc_module_common_setup

    local target="${__rayrc_data_dir}/netrc"
    local link="${HOME}/.netrc"

    ## 認証情報を置くので、自分以外は入れないようにする
    chmod 700 "${__rayrc_data_dir}" || return 8

    source "${__rayrc_ctl_dir}/netrc.zsh"
    __rayrc_netrc_pull
    __rayrc_netrc_build
    local rc=$?
    unset -f __rayrc_netrc_build __rayrc_netrc_pull __rayrc_netrc_refresh_async
    [[ ${rc} -eq 0 ]] || return 8
    [[ -f "${target}" ]] && { chmod 600 "${target}" || return 8; }

    [[ -s "${target}" ]] || return 0

    [[ -L "${link}" && "$(readlink "${link}")" == "${target}" ]] && return 0

    if [[ -e "${link}" || -L "${link}" ]]; then
        local backup
        backup="$(__rayrc_backup_dir)" || return 8
        chmod 700 "${backup}" || return 8
        local dest="${backup}/.netrc"
        [[ -e "${dest}" || -L "${dest}" ]] && dest="${dest}.$(date +%Y%m%d_%H%M%S)"
        mv "${link}" "${dest}" || {
            __rayrc_log_warn "failed to move ${link} to ${dest}; left it as it is"
            return 8
        }
        __rayrc_log_info "moved the previous ${link} to ${dest}"
    fi

    ln -s "${target}" "${link}" || {
        __rayrc_log_warn "failed to link ${link} to ${target}"
        return 8
    }
}

__rayrc_install
unset -f __rayrc_install
