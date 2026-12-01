#!/usr/bin/env zsh

## __rayrc_netrc_build
##
## ~/.ssh/*.netrc（ファイル名の C locale 順。ドットで始まる名前は含めない）を 1 つにつなぎ、
## データプレーンの ${__rayrc_data_dir}/netrc を作り直す。~/.netrc はこれへの symlink（install.zsh が張る）。
##   - 行頭（前に空白があってもよい）が # の行は消す。行末の CR も落とす（Windows で編集したファイル）
##   - 各ファイルの先頭と末尾の空行は落とし、ファイルの間には空行を 1 行置く。
##     ファイルの中の空行はそのまま残す（macdef の終わりの印になる）
##   - 中身が変わったときだけ、0600 の一時ファイルに書いて mv で置き換える
##     （同時に起動したシェルが、書きかけのファイルを読まないようにするため）。
##     変わらなければ fork しない。シェルが起動するたびに走るので
## netrc は最初に一致した entry を使う。同じ machine が複数のファイルにあれば、先に並ぶファイルの entry が効く。
## 同じ本文が netrc.sh にもある（glob の書き方だけが違う）。
__rayrc_netrc_build() {
    local LC_ALL=C
    local out="${__rayrc_data_dir}/netrc"
    local merged="" chunk blanks f line trimmed

    for f in "${HOME}"/.ssh/*.netrc(N); do
        [[ -f "${f}" && -r "${f}" ]] || continue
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
