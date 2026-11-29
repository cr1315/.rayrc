######################################################################
#
# Facade — the module system (I8), the install options, and the rc file
#
######################################################################

__rayrc_module_common_setup() {
    ## idempotency guard — 同一モジュールで2回呼ばれても二重に積み上がらない
    if [[ "${__rayrc_ctl_dir}" == *"/${__rayrc_package}" ]]; then
        return
    fi

    __rayrc_ctl_dir="${__rayrc_ctl_dir:-${__rayrc_main_dir}}/${__rayrc_package}"
    # echo "__rayrc_module_common_setup: \${__rayrc_ctl_dir}: ${__rayrc_ctl_dir}"

    __rayrc_data_dir="${__rayrc_data_dir:-${__rayrc_libs_dir}}/${__rayrc_package:3}"
    # echo "__rayrc_module_common_setup: \${__rayrc_data_dir}: ${__rayrc_data_dir}"
    if [[ ! -d "${__rayrc_data_dir}" ]]; then
        mkdir -p "${__rayrc_data_dir}"
    fi
}

# __rayrc_list_modules <dir> <phase>
#
# <dir> の子のうち、<phase>.zsh があり disabled が無いものの名前を、並び順に配列 reply へ入れる。
# 子の中へは降りない（降りるかどうかは、子の <phase>.zsh が facade を呼ぶか＝delegate かで決まる）。
# facade と install --fzf の候補作りが、この同じ規則を使う。
# bash 版は 1 行 1 つで出力するが、zsh は $(...) の fork を避けて reply で返す
# （main.zsh はシェルの起動ごとに facade を回すので）。呼び出し側は、すぐに自分の local へ写すこと。
__rayrc_list_modules() {
    local dir="$1"
    local script_name="$2.zsh"

    local _name_dir
    reply=()
    ## (N/): ディレクトリのみ・該当なしなら空。並びは名前順（bash 側の `ls -1` と同じ）
    for _name_dir in "${dir}"/*(N/); do
        if [[ -f "${_name_dir}/${script_name}" &&
              ! -f "${_name_dir}/disabled" ]]; then
            reply+=("${_name_dir:t}")
        fi
    done
}

######################################################################
# __rayrc_source_facade <mode>
#
# mode: install | uninstall | main → sources <mode>.zsh in each module
#
# スキャンディレクトリの決定:
#   __rayrc_ctl_dir が設定済み → そのディレクトリ（モジュール内からの呼び出し）
#   未設定 → __rayrc_main_dir（トップレベルからの呼び出し）
#
__rayrc_source_facade() {
    local mode="$1"
    local script_name="${mode}.zsh"
    local scan_dir="${__rayrc_ctl_dir:-${__rayrc_main_dir}}"

    ## save caller state (zsh も dynamic scoping — 子関数は親の local を上書きできるため)
    local saved_ctl_dir="${__rayrc_ctl_dir}"
    local saved_data_dir="${__rayrc_data_dir}"
    local saved_package="${__rayrc_package}"

    ## ループ内で local を再宣言すると、zsh は既存の値を表示してしまうので先に宣言する
    local _pkg
    local _token
    local -a _pkgs
    local -a _saved_filter
    local -a reply

    ## reply（この関数の local。dynamic scoping で __rayrc_list_modules が書く）は
    ## 子の facade も使うので、ループの前に自分の local へ写す
    __rayrc_list_modules "${scan_dir}" "${mode}"
    _pkgs=("${reply[@]}")
    for _pkg in "${_pkgs[@]}"; do
        ## 毎イテレーション親の状態にリセット（兄弟モジュール間の汚染防止）
        __rayrc_ctl_dir="${saved_ctl_dir}"
        __rayrc_data_dir="${saved_data_dir}"
        __rayrc_package="${_pkg}"

        _saved_filter=("${__rayrc_install_filter[@]}")
        if [[ "${#__rayrc_install_filter[@]}" -gt 0 ]]; then
            _token="${__rayrc_install_filter[1]}"
            if [[ "${_token}" != "*" && "${_pkg}" != *"${_token}"* ]]; then
                continue
            fi
            __rayrc_install_filter=("${(@)__rayrc_install_filter[2,-1]}")
        fi

        if [[ "${mode}" == "install" ]]; then
            __rayrc_log_info "setting up for ${_pkg:3}.."
        fi

        source "${scan_dir}/${_pkg}/${script_name}"
        __rayrc_install_filter=("${_saved_filter[@]}")
    done

    ## restore caller state（呼び出し元モジュールの変数を復元）
    __rayrc_ctl_dir="${saved_ctl_dir}"
    __rayrc_data_dir="${saved_data_dir}"
    __rayrc_package="${saved_package}"
}

######################################################################
#
# parameters
#
######################################################################
# Parses __rayrc_prms:
#   --filter a,b,c → __rayrc_install_filter=(a b c)
#   --fzf          → __rayrc_install_fzf=true (the filter is picked with fzf; see src/install.zsh)
# __rayrc_install_filter / __rayrc_install_fzf must be declared (local) in the caller's scope.
# Returns 8 when both are given.
__rayrc_parse_args() {
    local i
    for ((i = 1; i <= ${#__rayrc_prms[@]}; i++)); do
        case "${__rayrc_prms[$i]}" in
        --filter)
            i=$((i + 1))
            __rayrc_install_filter=("${(@s:,:)__rayrc_prms[$i]}")
            ;;
        --fzf)
            __rayrc_install_fzf=true
            ;;
        esac
    done

    if [[ "${__rayrc_install_fzf}" == true && "${#__rayrc_install_filter[@]}" -gt 0 ]]; then
        __rayrc_log_warn "--fzf and --filter cannot be used together"
        return 8
    fi
}

######################################################################
#
# rc file
#
######################################################################
## __rayrc_sed_inplace <file> <sed args...>
##
## `sed -i` that works the same with GNU and BSD (macOS) sed, which disagree on
## the backup-suffix argument (BSD takes `sed -i -e ...` as suffix "-e").
## Writing back through `cat >` also keeps a symlinked file (dotfile managers) intact.
__rayrc_sed_inplace() {
    local file="$1"
    shift

    local tmp
    tmp="$(mktemp)" || return 8

    if ! sed "$@" "${file}" >"${tmp}"; then
        rm -f "${tmp}"
        return 8
    fi
    cat "${tmp}" >"${file}"
    rm -f "${tmp}"
}

## __rayrc_rc_block <rc file> [<line>]
##
## rc ファイルへの登録を、install.ps1 と同じくマーカーで囲んだ managed block で管理する:
##   # >>> rayrc >>>
##   <line>
##   # <<< rayrc <<<
##
## <line> あり（登録）:
##   - managed block があれば、その場で置き換える（複数あれば最初の 1 つに畳む）
##   - 無ければ、旧形式の行（マーカー導入前の `.rayrc.../main.(sh|zsh)`）を消してから末尾に追記する
## <line> なし（削除）:
##   - managed block と旧形式の行の両方を消す
## マーカーの数が合わない（手で壊された）ときは、何も書き換えずに 8 を返す。
__rayrc_rc_block() {
    local rc="$1"
    local line="${2-}"
    local begin='# >>> rayrc >>>'
    local end='# <<< rayrc <<<'

    local n_begin n_end
    n_begin="$(grep -cxF "${begin}" "${rc}")"
    n_end="$(grep -cxF "${end}" "${rc}")"
    if [[ "${n_begin}" -ne "${n_end}" ]]; then
        __rayrc_log_warn "unbalanced rayrc markers in ${rc}, please fix it by hand"
        return 8
    fi

    if [[ "${n_begin}" -gt 0 ]]; then
        ## sed の a/c/r は GNU と BSD で書式が違うので、行単位で組み立て直す
        local tmp cur
        local in_block=false
        local replaced=false
        tmp="$(mktemp)" || return 8
        while IFS= read -r cur || [[ -n "${cur}" ]]; do
            if ${in_block}; then
                [[ "${cur}" == "${end}" ]] && in_block=false
            elif [[ "${cur}" == "${begin}" ]]; then
                in_block=true
                if ! ${replaced} && [[ -n "${line}" ]]; then
                    printf '%s\n%s\n%s\n' "${begin}" "${line}" "${end}"
                fi
                replaced=true
            else
                printf '%s\n' "${cur}"
            fi
        done <"${rc}" >"${tmp}"
        cat "${tmp}" >"${rc}"
        rm -f "${tmp}"

        [[ -n "${line}" ]] && return 0
    fi

    __rayrc_sed_inplace "${rc}" -E -e '/\.rayrc.*\/main\.(sh|zsh)/ d' || return 8
    [[ -z "${line}" ]] && return 0

    ## 末尾に改行の無いファイルへ追記しても、最終行とつながらないようにする
    if [[ -s "${rc}" && -n "$(tail -c 1 "${rc}")" ]]; then
        printf '\n' >>"${rc}"
    fi
    printf '%s\n%s\n%s\n' "${begin}" "${line}" "${end}" >>"${rc}"
}

## the entry unsets these at its end (src/{install,main,uninstall}.zsh)
__rayrc_core_fns+=(__rayrc_module_common_setup __rayrc_list_modules __rayrc_source_facade)
__rayrc_core_fns+=(__rayrc_parse_args __rayrc_sed_inplace __rayrc_rc_block)
