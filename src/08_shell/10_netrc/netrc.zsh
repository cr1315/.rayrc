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
## fd が無ければ、今の netrc はそのまま残す。fd は 06_filesearch/10_fd が libs/bin に入れる。
## netrc は最初に一致した entry を使う。同じ machine が複数のファイルにあれば、先に並ぶファイルの entry が効く。
## 同じ本文が netrc.sh にもある（glob の書き方だけが違う）。
__rayrc_netrc_build() {
    local LC_ALL=C
    local out="${__rayrc_data_dir}/netrc"
    local fd="${__rayrc_bin_dir}/fd"
    local ssh="${HOME}/.ssh"
    local tmp="${__rayrc_data_dir}/tmp.$$"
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

    (umask 077 && printf '%s' "${merged}" >"${out}.$$" && mv -f "${out}.$$" "${out}") || {
        rm -f "${out}.$$"
        __rayrc_log_warn "failed to write ${out}"
        return 8
    }
}
