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
##   - ( ... & ) で二重に fork する: job table に載らないので、[1] <pid> / done が出ず、シェルが終わるときにシェルが job に送る HUP も届かない。
##     stdin / stdout / stderr も端末から外す（job の通知が消えるのは fork の側、コマンドの出力が消えるのはこちらの側）
##   - rc を読んでいる間は、端末があっても job control がまだ効かず、job は起動したシェルの process group に残る
##     （SIGINT / SIGQUIT は、job control のない非同期の job では初めから無視される）。そのため:
##     - 端末のないシェル（stdin が端末でない）からは何もしない。zsh -ilc で環境を読み取るプローブ（Orca は 1 時間おき。
##       VS Code の環境の解決も同じ形）は人の使うシェルではなく、終わると process group ごと kill されることがある
##       （Orca は SIGKILL で消す）。SIGKILL は防げず、zsh には job を別の group に移す手段もない（setopt monitor は端末なしでは拒まれる）
##     - job は SIGHUP を無視する（nohup と同じ。exec した <command> にも引き継がれる）。起動してすぐ端末を閉じると、
##       kernel が前面の process group、つまり job にも SIGHUP を送る
##   - <command> の出力は、失敗した（0 以外で終わった）ときだけ <name>.err に残す。次に起動したシェルがそれを見て警告し、
##     次に成功したときに消す。kill された run が残した <name>.err.<pid> も、次の run が <name>.err に移す
##     （SIGKILL は trap できないので、死んだ側ではなく次の側が拾う）
##   - 同時に起動したシェル（tmux の pane など）から重ねて走らせないよう、<name>.lock（mkdir。中の pid に持ち主を書く）で
##     1 本に絞る。持ち主が生きていれば何もしない。死んでいれば lock を外して取り直す。pid がまだ書かれていない lock は、
##     60 分を過ぎたら外す。2 つのシェルが同時に同じ死んだ lock を外すと、まれに 2 本走る（<command> は二重に走っても
##     壊れないものに限る）
## <command> はシェル関数でもよい: fork した子は、親の関数をそのまま持っている（呼んだ後に親で unset -f してよい）。
## 子の中のプロセスの id は $$ ではなく sysparams[pid]（zsh/system。subshell の $$ は親と同じ）。
## 同じ本文が async.sh にもある（プロセスの id の取り方と、空の glob の扱いだけが違う）。
zmodload -F zsh/system p:sysparams
__rayrc_run_async() {
    local name="$1"
    shift
    local err="${__rayrc_data_dir}/${name}.err"
    local lock="${__rayrc_data_dir}/${name}.lock"

    [[ -t 0 ]] || return 0
    [[ -e "${err}" ]] && __rayrc_log_warn "the last background ${name} failed; see ${err}"

    (
        (
            trap '' HUP
            owner="$(cat "${lock}/pid" 2>/dev/null)"
            if [[ -n "${owner}" ]]; then
                kill -0 "${owner}" 2>/dev/null || {
                    rm -f "${lock}/pid"
                    rmdir "${lock}"
                }
            elif [[ -n "$(find "${lock}" -prune -mmin +60 2>/dev/null)" ]]; then
                rm -f "${lock}/pid"
                rmdir "${lock}"
            fi
            mkdir "${lock}" || exit 0
            echo "${sysparams[pid]}" >"${lock}/pid"
            for left in "${err}".*(N); do
                echo "(rayrc: this run was killed before it finished)" >>"${left}"
                mv -f "${left}" "${err}"
            done
            log="${err}.${sysparams[pid]}"
            "$@" >"${log}" 2>&1
            if [[ $? -eq 0 ]]; then
                rm -f "${err}" "${log}"
            else
                mv -f "${log}" "${err}"
            fi
            rm -f "${lock}/pid"
            rmdir "${lock}"
        ) </dev/null >/dev/null 2>&1 &
    )
}

## the entry unsets these at its end (src/{install,main,uninstall}.zsh)
__rayrc_core_fns+=(__rayrc_run_async)
