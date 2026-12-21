#!/usr/bin/env zsh

## __rayrc_netrc_build
##
## ~/.ssh 以下の *.netrc を、深さに制限なく fd で探して 1 つにつなぎ、データプレーンの
## ${__rayrc_data_dir}/netrc を作り直す。~/.netrc はこれへの symlink（install.zsh が張る）。
##   1. 見つけたファイルを一時フォルダ（${__rayrc_data_dir}/tmp.<pid>）へ、名前を変えてコピーする:
##        10_git.netrc        → 10_git.netrc
##        nissan/10_git.netrc → 10_git@nissan.netrc（フォルダの / は _ に）
##      つなぐ順番はこの名前の C locale 順。先頭に番号を付ければ、フォルダをまたいで順番を決められる。
##      同じ番号と名前なら、フォルダの名前の順になる
##   2. fd の既定どおり、ドットで始まるファイルとフォルダ（~/.ssh/.git など）は探さず、symlink の先も辿らない。
##      --no-ignore: ~/.ssh が git repo で、*.netrc を .gitignore に入れても見つかるように
##   3. 中身は手を加えずにつなぐ（コメントも残す）。各ファイルの前に元のパスの見出しを置き、
##      ファイルの間は空行を 2 行あける。末尾に改行が無いファイルにだけ、改行を足す。
##      見出しのパスの行が `# ` で始まるのは Python の netrc のため: entry の外では、最初のトークンが
##      ちょうど # 1 文字の行しか読み飛ばさない（`## text` は text を machine 等と読もうとして落ちる）
##   4. 中身が変わったときだけ、0600 の一時ファイルに書いて mv で置き換える
##      （同時に起動したシェルが、書きかけのファイルを読まないようにするため）
## 一時フォルダをプロセスごとに分けるのも同じ理由（tmux で pane を同時に開いたときなど）。
## プロセスの id は $$ ではなく sysparams[pid]（zsh/system）: background の build（__rayrc_netrc_refresh_async）は
## subshell で、$$ が親と同じになるため。
## fd が無ければ、今の netrc はそのまま残す。fd は filesearch/fd が libs/bin に入れる。
## netrc は最初に一致した entry を使う。同じ machine が複数のファイルにあれば、先に並ぶファイルの entry が効く。
## 同じ本文が netrc.sh にもある（glob の書き方と、プロセスの id の取り方だけが違う）。
zmodload -F zsh/system p:sysparams
__rayrc_netrc_build() {
    local LC_ALL=C
    local out="${__rayrc_data_dir}/netrc"
    local fd="${__rayrc_bin_dir}/fd"
    local ssh="${HOME}/.ssh"
    local pid="${sysparams[pid]}"
    local tmp="${__rayrc_data_dir}/tmp.${pid}"
    local bar="#######################################################################"

    [[ -x "${fd}" ]] || {
        __rayrc_log_warn "fd not found at ${fd}; ${out} is left as it is"
        return 8
    }

    rm -rf "${tmp}" && mkdir -m 700 "${tmp}" || {
        __rayrc_log_warn "failed to create ${tmp}"
        return 8
    }

    ## origin[<一時フォルダでの名前>] = ~/.ssh からの相対パス（見出しに使う）
    local -A origin=()
    local rel name
    if [[ -d "${ssh}" ]]; then
        while IFS= read -r -d '' rel; do
            rel="${rel#./}"
            name="${rel##*/}"
            name="${name%.netrc}"
            [[ "${rel}" == */* ]] && name+="@${rel%/*}" && name="${name//\//_}"
            name+=".netrc"
            if [[ -e "${tmp}/${name}" ]]; then
                __rayrc_log_warn "~/.ssh/${rel} is skipped: ${name} is already taken by another file"
                continue
            fi
            if cp "${ssh}/${rel}" "${tmp}/${name}"; then
                origin[${name}]="${rel}"
            else
                __rayrc_log_warn "failed to copy ~/.ssh/${rel}; skipped"
            fi
        done < <("${fd}" --base-directory "${ssh}" --no-ignore --case-sensitive --type f --glob '*.netrc' --print0)
    fi

    local merged="" sep="" f content
    for f in "${tmp}"/*.netrc(N); do
        [[ -f "${f}" ]] || continue
        content=""
        IFS= read -r -d '' content <"${f}"
        [[ -n "${content}" && "${content}" != *$'\n' ]] && content+=$'\n'
        merged+="${sep}${bar}"$'\n##\n'"# ~/.ssh/${origin[${f##*/}]}"$'\n##\n'"${bar}"$'\n'"${content}"
        sep=$'\n\n'
    done
    rm -rf "${tmp}"

    local current=""
    if [[ -f "${out}" ]]; then
        IFS= read -r -d '' current <"${out}"
        [[ "${merged}" == "${current}" ]] && return 0
    else
        ## 元が 1 つも無く、まだ作っていない: 空のファイルを毎回書きに行かない
        [[ -z "${merged}" ]] && return 0
    fi

    (umask 077 && printf '%s' "${merged}" >"${out}.${pid}" && mv -f "${out}.${pid}" "${out}") || {
        rm -f "${out}.${pid}"
        __rayrc_log_warn "failed to write ${out}"
        return 8
    }
}

## __rayrc_netrc_pull
##
## build の前提は ~/.ssh が最新であること。~/.ssh が git repo なら、upstream へ fast-forward だけで追いつく。
##   - 何もせずに 0: git が無い / ~/.ssh が repo の top でない（$HOME など、親の repo の中にあるだけ） / upstream が無い
##   - git fetch のあと git merge --ff-only @{u}。pull を使わないのは、pull.rebase などの設定で振る舞いを変えないため。
##     ff できない（手元にしか無い commit と分かれた、作業中の変更とぶつかる）なら、何も変えずに警告して 8
##   - 端末には何も聞かない: background でも controlling tty は残るので、ssh は /dev/tty で passphrase や host key を聞いてくる。
##     ssh には -o BatchMode=yes を足して、聞く代わりに失敗させる。GIT_SSH_COMMAND か core.sshCommand があれば、その後ろに足す
##     （GIT_SSH だけなら、後ろに足せないので触らない）。https の remote には GIT_TERMINAL_PROMPT=0
##   - umask 077: pull で増えたり書き換わったりしたファイルを 0600 にする
##     （git が持つのは実行 bit だけなので、既定の umask 022 では鍵も *.netrc も 0644 で書かれる）
## 同じ本文が netrc.sh にもある。
__rayrc_netrc_pull() {
    local ssh="${HOME}/.ssh"

    command -v git >/dev/null 2>&1 || return 0
    local top
    top="$(git -C "${ssh}" rev-parse --show-toplevel 2>/dev/null)" || return 0
    [[ "${top}" -ef "${ssh}" ]] || return 0
    git -C "${ssh}" rev-parse --symbolic-full-name '@{u}' >/dev/null 2>&1 || return 0

    local ssh_cmd="${GIT_SSH_COMMAND:-$(git -C "${ssh}" config --get core.sshCommand)}"
    [[ -n "${ssh_cmd}" || -z "${GIT_SSH-}" ]] && ssh_cmd="${ssh_cmd:-ssh} -o BatchMode=yes -o ConnectTimeout=10"

    (
        umask 077
        export GIT_TERMINAL_PROMPT=0
        [[ -n "${ssh_cmd}" ]] && export GIT_SSH_COMMAND="${ssh_cmd}"
        git -C "${ssh}" fetch --quiet && git -C "${ssh}" merge --ff-only --quiet '@{u}'
    ) </dev/null || {
        __rayrc_log_warn "failed to fast-forward ~/.ssh to its upstream; ~/.netrc is built from ~/.ssh as it is"
        return 8
    }
}

## __rayrc_netrc_refresh_async
##
## __rayrc_netrc_pull → __rayrc_netrc_build を background で走らせる。シェルの起動は pull（ネットワーク）を待たない。
##   - 前回の background が失敗していたら（refresh.err があれば）、1 行だけ警告する
##   - ~/.ssh/.git が無ければ、ここで終わり（fork もしない）
##   - ( ... & ) で二重に fork する: job table に載らないので、[1] <pid> / done が出ず、シェルが終わるときの HUP も送られない
##   - stdin / stdout / stderr は端末から外す（プロンプトに割り込まないように）。出力は、失敗したときだけ refresh.err に残す。
##     次に起動したシェルがそれを見て警告し、次に成功した background が消す
##   - 同時に起動したシェル（tmux の pane など）の fetch / merge が .git の lock でぶつからないよう、
##     refresh.lock（mkdir）で 1 本に絞る。取れなければ何もしない。kill されて残った lock は、10 分を過ぎたら外す
## 呼び出し元が build を同期で済ませてから呼ぶ前提（veracode の main は、そちらの ~/.netrc を読む: C9）。
## ここで変わるのは pull で入ってきた分だけで、今のシェルでは、変わった後に ~/.netrc を読むコマンドから効く。
## 同じ本文が netrc.sh にもある（プロセスの id の取り方だけが違う）。
__rayrc_netrc_refresh_async() {
    local err="${__rayrc_data_dir}/refresh.err"
    local lock="${__rayrc_data_dir}/refresh.lock"

    [[ -e "${err}" ]] && __rayrc_log_warn "the last background refresh of ~/.netrc failed; see ${err}"
    [[ -e "${HOME}/.ssh/.git" ]] || return 0

    (
        (
            [[ -n "$(find "${lock}" -prune -mmin +10 2>/dev/null)" ]] && rmdir "${lock}"
            mkdir "${lock}" || exit 0
            log="${err}.${sysparams[pid]}"
            { __rayrc_netrc_pull && __rayrc_netrc_build; } >"${log}" 2>&1
            if [[ $? -eq 0 ]]; then
                rm -f "${err}" "${log}"
            else
                mv -f "${log}" "${err}"
            fi
            rmdir "${lock}"
        ) </dev/null >/dev/null 2>&1 &
    )
}
