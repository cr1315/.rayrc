######################################################################
#
# Installer — fetch a release, extract it, and place the binaries into libs/bin
#
######################################################################
## we'd like to install some famous, useful tools from github to this workstation..
__rayrc_github_downloader() {
    local bin_name
    local target_path

    bin_name="$1"
    target_path="$2"
    shift
    shift

    local release_links
    local release_links_lazy_url
    local downloaded_link

    ## https://stackoverflow.com/questions/16703647/why-does-curl-return-error-23-failed-writing-body
    release_links="$(curl -sfL "https://github.com/${bin_name}/releases/latest")"

    ## github changed real links to lazy-data..
    if echo "$release_links" | grep '/expanded_assets' >&/dev/null; then
        release_links_lazy_url="$(echo "$release_links" | grep '/expanded_assets' | grep -oE 'src="[^"]*' | grep -oE 'http.*')"
        release_links="$(curl -sfL "${release_links_lazy_url}")"
    fi
    if release_links="$(echo "$release_links" | grep 'href="' | grep 'download/')"; then
        # echo "release_links: ${release_links}"
        true
    else
        ## fail fast..
        echo "unable to extract download link for ${bin_name}:"
        echo "release_links: ${release_links}"
        return 8
    fi

    # while [[ `echo "$release_links" | wc -l` -gt 1 && -n "$1" ]]; do
    while [[ $(echo "$release_links" | wc -l) -gt 1 && ! "$1" =~ ^[[:space:]]*$ ]]; do
        release_links="$(echo "$release_links" | grep -E "$1")"
        shift
    done

    if [[ $(echo "$release_links" | wc -l) -ne 1 || "$release_links" =~ ^[[:space:]]*$ ]]; then
        echo "unable to extract download link for ${bin_name}:"
        echo "release_links: ${release_links}"
        return 8
    fi

    downloaded_link="$(echo "$release_links" | grep -oE 'href="[^"]+' | grep -oE '/.*')"
    # echo "https://github.com${downloaded_link}"
    curl -fsL "https://github.com${downloaded_link}" --create-dirs -o "${target_path}"
    return 0
}

## __rayrc_cqi_downloader <crate> <target> <file>
##
## cargo-quickinstall（cargo-bins/cargo-quickinstall）がビルドして置いている <crate> の
## <target> 向け tarball を <file> に落とす。上流が出していない target（macOS の eza など）向け。
##   - 版は cqi 自身の tag（<crate>-<x.y.z>）から決める。上流の latest を使うと、cqi のビルドが
##     追いつくまで（10 日ほど）404 になる。cqi の releases/latest は repo 全体の最新なので使えない
##   - tag の一覧は git ls-remote で取る（protocol v2 の ref-prefix で server 側が絞る。
##     GitHub API の rate limit に当たらない。git は 00_bootstrap/00_prereq が入れている）
##   - tag があっても <target> の asset が無いことがある（eza-0.18.24 など）ので、新しい版から順に最大 5 つ試す
##   - 並べ替えは sort -V ではなく数値の 3 キーで行う（BSD / GNU の差を避ける）
## bash / zsh の両方で同じ本文が動く（core/installer.zsh にも同じものを置いている）。
__rayrc_cqi_downloader() {
    local crate="$1"
    local target="$2"
    local file="$3"
    local repo="https://github.com/cargo-bins/cargo-quickinstall"

    local versions ver
    local tries=0
    versions="$(GIT_TERMINAL_PROMPT=0 git -c protocol.version=2 \
        ls-remote --tags --refs "${repo}" "refs/tags/${crate}-*" 2>/dev/null |
        sed -n -E "s#^.*refs/tags/${crate}-([0-9]+\.[0-9]+\.[0-9]+)\$#\1#p" |
        sort -t. -k1,1nr -k2,2nr -k3,3nr)"
    if [[ -z "${versions}" ]]; then
        __rayrc_log_warn "no ${crate} release found in cargo-quickinstall"
        return 8
    fi

    while IFS= read -r ver; do
        tries=$((tries + 1))
        [[ "${tries}" -le 5 ]] || break
        rm -f "${file}"
        if curl -fsL "${repo}/releases/download/${crate}-${ver}/${crate}-${ver}-${target}.tar.gz" \
            --create-dirs -o "${file}"; then
            return 0
        fi
    done <<<"${versions}"

    rm -f "${file}"
    __rayrc_log_warn "no ${crate} build for ${target} in cargo-quickinstall"
    return 8
}

## __rayrc_install_binary <file> <pattern>[=<name>] [<pattern>[=<name>]...]
##
## ダウンロードした <file> からバイナリを取り出して ${__rayrc_bin_dir}/<name> に置き、<file> は消す。
##   - <file> が .tar.gz / .tgz / .tar.xz / .tar.bz2 / .zip のとき: 一時ディレクトリに展開し、
##     ファイル名が <pattern>（find -name の glob）に一致するものを深さを問わず探す。
##     アーカイブが平らか、トップにディレクトリを持つかを気にしなくてよい
##     （GNU tar の --transform / bsdtar の --strip-components の違いもここで消える）
##   - それ以外のとき: <file> そのものがバイナリ。最初の <pattern>（または <name>）の名前で置く
##   - <name> を省くと <pattern> をそのまま名前にする（例: 'gdu_*=gdu'、'bat'）
## 置き換えは bin dir 内の一時ファイルからの mv で行う（実行中のバイナリでも ETXTBSY にならない）。
## bash / zsh の両方で同じ本文が動く（core/installer.zsh にも同じものを置いている）。
__rayrc_install_binary() {
    local file="$1"
    shift

    local spec pattern name found work err
    local rc=0

    if [[ ! -f "${file}" ]]; then
        __rayrc_log_warn "downloaded file not found: ${file}"
        return 8
    fi

    case "${file}" in
        *.tar.gz | *.tgz | *.tar.xz | *.txz | *.tar.bz2 | *.tbz2 | *.zip)
            work="$(mktemp -d "${file}.XXXXXX")" || return 8
            case "${file}" in
                *.zip) err="$(unzip -qo "${file}" -d "${work}" 2>&1)" ;;
                *) err="$(tar xf "${file}" -C "${work}" 2>&1)" ;;
            esac
            if [[ $? -ne 0 ]]; then
                __rayrc_log_warn "failed to extract ${file##*/}: ${err}"
                rm -rf "${work}" "${file}"
                return 8
            fi

            for spec in "$@"; do
                pattern="${spec%%=*}"
                name="${spec#*=}"
                found="$(find "${work}" -type f -name "${pattern}" | head -n 1)"
                if [[ -z "${found}" ]]; then
                    __rayrc_log_warn "${pattern} not found in ${file##*/}"
                    rc=8
                    continue
                fi
                __rayrc_place_binary "${found}" "${name}" || rc=8
            done
            rm -rf "${work}"
            ;;
        *)
            spec="$1"
            __rayrc_place_binary "${file}" "${spec#*=}" || rc=8
            ;;
    esac

    rm -f "${file}"
    return "${rc}"
}

## __rayrc_place_binary <src> <name> — __rayrc_install_binary の下請け
__rayrc_place_binary() {
    local tmp="${__rayrc_bin_dir}/.${2}.rayrc_tmp"
    cp -f "$1" "${tmp}" && chmod 755 "${tmp}" && mv -f "${tmp}" "${__rayrc_bin_dir}/${2}" || {
        rm -f "${tmp}"
        __rayrc_log_warn "failed to place ${2} into ${__rayrc_bin_dir}"
        return 8
    }
}

## __rayrc_require <cmd>[=<pkg>] [<cmd>[=<pkg>]...]
##
## 前提のコマンドがそろっていなければ、system の pm で入れる（00_bootstrap/00_prereq が使う）。
##   - そろっていれば何もしない（command -v を見るだけ。pm も sudo も呼ばない）
##   - root なら直接、root でなければ `sudo -n true` が通るときだけ sudo を付けて入れる（パスワードは聞かない）
##   - repo の更新（__rayrc_pm_update_repo）は、実際に入れるときだけ、1 回の呼び出しにつき 1 回
##   - 入れられない（pm が無い・権限が無い・入れても見つからない）ときは、足りないものと
##     実行すべきコマンドを出して 8 を返す
## <pkg> はパッケージ名がコマンド名と違うときだけ書く（例: xz=xz-utils）。
## pm の呼び方は core/detect.sh の facts（__rayrc_package_manager / __rayrc_pm_update_repo / __rayrc_pm_install）。
## bash / zsh で同じ動き（zsh 版は ${=...} で語に分ける）。
__rayrc_require() {
    local spec
    local -a missing=()
    local -a pkgs=()
    for spec in "$@"; do
        command -v "${spec%%=*}" >/dev/null 2>&1 && continue
        missing+=("${spec%%=*}")
        pkgs+=("${spec#*=}")
    done
    [[ "${#missing[@]}" -eq 0 ]] && return 0

    local sudo=""
    local can=true
    if [[ -z "${__rayrc_pm_install}" ]]; then
        can=false
    elif [[ "${EUID}" -ne 0 ]]; then
        if command -v sudo >/dev/null 2>&1 && sudo -n true >/dev/null 2>&1; then
            sudo="sudo"
        else
            can=false
        fi
    fi

    if ${can}; then
        ${sudo} ${__rayrc_pm_update_repo} >&/dev/null
        ${sudo} ${__rayrc_pm_install} "${pkgs[@]}" >&/dev/null

        local -a still=()
        for spec in "${missing[@]}"; do
            command -v "${spec}" >/dev/null 2>&1 || still+=("${spec}")
        done
        if [[ "${#still[@]}" -eq 0 ]]; then
            __rayrc_log_info "installed ${pkgs[*]} with ${__rayrc_package_manager}"
            return 0
        fi
        missing=("${still[@]}")
    fi

    __rayrc_log_warn "missing: ${missing[*]}"
    if [[ -n "${__rayrc_pm_install}" ]]; then
        local prefix=""
        [[ "${EUID}" -ne 0 ]] && prefix="sudo "
        __rayrc_log_warn "install them, then run the install again:"
        __rayrc_log_warn "    ${prefix}${__rayrc_pm_update_repo} && ${prefix}${__rayrc_pm_install} ${pkgs[*]}"
    else
        __rayrc_log_warn "no package manager is known for this OS: install them by hand, then run the install again"
        if [[ "${__rayrc_facts_os_type}" == "macos" && " ${missing[*]} " == *" git "* ]]; then
            __rayrc_log_warn "    (git on macOS: xcode-select --install)"
        fi
    fi
    return 8
}

## __rayrc_backup_dir
##
## このモジュールの退避先 ~/.local/rayrc/backup/<data path>/（例: gui/iterm2）を作り、そのパスを出す。
## rayrc が上書きする前のユーザーの設定は、すべてここへ寄せる（モジュールごとに分かれる）。
## 同じ本文が core/installer.zsh にもある。
__rayrc_backup_dir() {
    local dir="${HOME}/.local/rayrc/backup/${__rayrc_data_dir#"${__rayrc_libs_dir}/"}"
    mkdir -p "${dir}" || {
        __rayrc_log_warn "failed to create the backup dir ${dir}"
        return 8
    }
    printf '%s\n' "${dir}"
}

## the entry unsets these at its end (src/{install,main,uninstall}.sh).
## __rayrc_github_downloader is left on purpose: it is handy on its own.
__rayrc_core_fns+=(__rayrc_cqi_downloader __rayrc_install_binary __rayrc_place_binary)
__rayrc_core_fns+=(__rayrc_require __rayrc_backup_dir)
