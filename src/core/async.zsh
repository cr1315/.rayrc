#!/usr/bin/env zsh

######################################################################
#
# Background jobs
#
######################################################################
## __rayrc_run_async <name> <command> [<arg>...]
##
## <command> を background で走らせる。シェルの起動を待たせず、端末に何も出さない。
## main.zsh から、ネットワークを待つ処理（git pull、claude update など）を起動のたびに走らせるためのもの。
##   - 状態は、呼んだモジュールのデータプレーンに置く: ${__rayrc_data_dir}/<name>.err / <name>.lock
##   - 前回の <name> が失敗していたら（<name>.err があれば）、1 行だけ警告する
##   - ( ... & ) で二重に fork する: job table に載らないので、[1] <pid> / done が出ず、シェルが終わるときの HUP も送られない。
##     stdin / stdout / stderr も端末から外す（job の通知が消えるのは fork の側、コマンドの出力が消えるのはこちらの側）
##   - <command> の出力は、失敗した（0 以外で終わった）ときだけ <name>.err に残す。次に起動したシェルがそれを見て警告し、
##     次に成功したときに消す
##   - 同時に起動したシェル（tmux の pane など）から重ねて走らせないよう、<name>.lock（mkdir）で 1 本に絞る。
##     取れなければ何もしない。kill されて残った lock は、60 分を過ぎたら外す
## <command> はシェル関数でもよい: fork した子は、親の関数をそのまま持っている（呼んだ後に親で unset -f してよい）。
## 子の中のプロセスの id は $$ ではなく sysparams[pid]（zsh/system。subshell の $$ は親と同じ）。
## 同じ本文が async.sh にもある（プロセスの id の取り方だけが違う）。
zmodload -F zsh/system p:sysparams
__rayrc_run_async() {
    local name="$1"
    shift
    local err="${__rayrc_data_dir}/${name}.err"
    local lock="${__rayrc_data_dir}/${name}.lock"

    [[ -e "${err}" ]] && __rayrc_log_warn "the last background ${name} failed; see ${err}"

    (
        (
            [[ -n "$(find "${lock}" -prune -mmin +60 2>/dev/null)" ]] && rmdir "${lock}"
            mkdir "${lock}" || exit 0
            log="${err}.${sysparams[pid]}"
            "$@" >"${log}" 2>&1
            if [[ $? -eq 0 ]]; then
                rm -f "${err}" "${log}"
            else
                mv -f "${log}" "${err}"
            fi
            rmdir "${lock}"
        ) </dev/null >/dev/null 2>&1 &
    )
}

## the entry unsets these at its end (src/{install,main,uninstall}.zsh)
__rayrc_core_fns+=(__rayrc_run_async)
