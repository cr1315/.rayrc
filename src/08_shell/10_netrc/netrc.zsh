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
##   3. 行頭（前に空白があってもよい）が # の行は消す。行末の CR も落とす（Windows で編集したファイル）。
##      各ファイルの先頭と末尾の空行は落とし、ファイルの間には空行を 1 行置く。
##      ファイルの中の空行はそのまま残す（macdef の終わりの印になる）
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

    [[ -x "${fd}" ]] || {
        __rayrc_log_warn "fd not found at ${fd}; ${out} is left as it is"
        return 8
    }

    rm -rf "${tmp}" && mkdir -m 700 "${tmp}" || {
        __rayrc_log_warn "failed to create ${tmp}"
        return 8
    }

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
            cp "${ssh}/${rel}" "${tmp}/${name}" || __rayrc_log_warn "failed to copy ~/.ssh/${rel}; skipped"
        done < <("${fd}" --base-directory "${ssh}" --no-ignore --case-sensitive --type f --glob '*.netrc' --print0)
    fi

    local merged="" chunk blanks f line trimmed
    for f in "${tmp}"/*.netrc(N); do
        [[ -f "${f}" ]] || continue
        chunk=""
        blanks=""
        while IFS= read -r line || [[ -n "${line}" ]]; do
            line="${line%$'\r'}"
            trimmed="${line#"${line%%[![:space:]]*}"}"
            [[ "${trimmed}" == '#'* ]] && continue
            if [[ -z "${trimmed}" ]]; then
                [[ -n "${chunk}" ]] && blanks+=$'\n'
                continue
            fi
            chunk+="${blanks}${line}"$'\n'
            blanks=""
        done <"${f}"
        [[ -n "${chunk}" ]] || continue
        [[ -n "${merged}" ]] && merged+=$'\n'
        merged+="${chunk}"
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
