#!/usr/bin/env bash
######################################################################
#
# src/10_viewer/48_lfscp/lfscp のテスト
#   pack は lf を使わず、LFSCP_SESSION を一時フォルダに向けてパスを引数で渡す
#   起動モードは LFSCP_LF で偽の lf を渡し、端末は script で用意する
#   usage: bash test/lfscp/lfscp.sh
#
######################################################################

set -uo pipefail

__rayrc_test_main() {
    local root bin tmp sess log code tag i n
    local pass=0 fail=0

    root="$(cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
    bin="${root}/src/10_viewer/48_lfscp/lfscp"
    tmp="$(mktemp -d)"
    ## 起動モードのセッションは /tmp/lfscp-* に作るので、テストごとの名前を付けて最後に消す
    tag="lfscptest$$"
    trap 'rm -rf -- "'"${tmp}"'" /tmp/lfscp-'"${tag}"'-*' RETURN

    export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com
    export GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com

    ## ---------- helpers ----------
    __rayrc_t_repo() { # <path> : コミット 1 つのリポジトリを作る
        mkdir -p "$1/sub"
        git -C "$1" init -q -b main
        echo a >"$1/a.txt"
        echo b >"$1/sub/b.txt"
        git -C "$1" add -A
        git -C "$1" commit -q -m init
    }
    __rayrc_t_session() { # <case> : 空のセッションを作り $sess に入れる
        sess="${tmp}/sess_$1"
        mkdir -p "${sess}/out" "${sess}/meta/work"
    }
    __rayrc_t_pack() { # <case> <args...> : 新しいセッションで pack して $code と $log を残す
        local c="$1"
        shift
        __rayrc_t_session "$c"
        __rayrc_t_pack_again "$@"
    }
    __rayrc_t_pack_again() { # <args...> : 今のセッションで pack を続けて実行する
        log="${sess}/log"
        LFSCP_SESSION="$sess" "$bin" pack "$@" >"$log" 2>&1
        code=$?
    }
    __rayrc_t_check() { # <name> <cond...>
        local name="$1"
        shift
        if "$@"; then
            echo "ok   ${name}"
            pass=$((pass + 1))
        else
            echo "FAIL ${name}"
            sed 's/^/       | /' "$log"
            fail=$((fail + 1))
        fi
    }
    __rayrc_t_count() { # <dir> : 中のファイル数（. で始まるものも数える）
        local n=0 f
        for f in "$1"/* "$1"/.[!.]* "$1"/..?*; do
            [[ -e "$f" ]] && n=$((n + 1))
        done
        echo "$n"
    }
    __rayrc_t_clean() { # meta/work に何も残っていない
        [[ $(__rayrc_t_count "${sess}/meta/work") -eq 0 ]]
    }
    __rayrc_t_fakebin() { # <dir> <除くコマンド> : 除くもの以外のコマンドだけを並べた PATH 用フォルダ
        local c p
        mkdir -p "$1"
        for c in bash env readlink dirname basename cat rm mv awk wc mkdir find id date cp cmp ln \
            git tar gzip bzip2 xz zip unzip python3; do
            [[ "$c" == "$2" ]] && continue
            p="$(type -P "$c")" && ln -s "$p" "$1/$c"
        done
    }

    ## ---------- fixtures ----------
    __rayrc_t_repo "${tmp}/r1"
    __rayrc_t_repo "${tmp}/r2"
    __rayrc_t_repo "${tmp}/p1/same"
    __rayrc_t_repo "${tmp}/p2/same"
    __rayrc_t_repo "${tmp}/.q1/.dotrepo"
    __rayrc_t_repo "${tmp}/.q2/dotrepo"
    mkdir -p "${tmp}/plain"
    echo x >"${tmp}/plain/x.txt"
    mkdir -p "${tmp}/empty"
    git -C "${tmp}/empty" init -q -b main
    __rayrc_t_repo "${tmp}/dirty"
    for i in 1 2 3 4 5 6 7; do echo "$i" >"${tmp}/dirty/new${i}.txt"; done
    echo changed >>"${tmp}/dirty/a.txt"
    git -C "${tmp}/r1" worktree add -q "${tmp}/wt" -b wtbranch

    ## ---------- pack の共通部分 ----------
    log="${tmp}/log_nosession"
    LFSCP_SESSION= "$bin" pack git-bundle "${tmp}/r1" >"$log" 2>&1
    code=$?
    __rayrc_t_check "LFSCP_SESSION が無い → 1" \
        eval '[[ $code -eq 1 ]] && grep -q "LFSCP_SESSION" "$log"'

    __rayrc_t_pack unknown no-such-format "${tmp}/r1"
    __rayrc_t_check "知らない形式 → 1" \
        eval '[[ $code -eq 1 ]] && grep -q "知らない形式" "$log"'

    __rayrc_t_pack traversal ../lfscp "${tmp}/r1"
    __rayrc_t_check "形式名にパスを入れる → 1" \
        eval '[[ $code -eq 1 ]] && grep -q "知らない形式" "$log"'

    __rayrc_t_session nogit
    __rayrc_t_fakebin "${tmp}/bin_nogit" git
    log="${sess}/log"
    PATH="${tmp}/bin_nogit" LFSCP_SESSION="$sess" "${tmp}/bin_nogit/bash" "$bin" pack git-bundle "${tmp}/r1" >"$log" 2>&1
    code=$?
    __rayrc_t_check "必要なコマンドが無い（git）→ 1、名前を表示、out/ は無傷" \
        eval '[[ $code -eq 1 && $(__rayrc_t_count "$sess/out") -eq 0 ]] && grep -q "必要なコマンドがない：git" "$log"'

    ## ---------- git-bundle ----------
    __rayrc_t_pack one git-bundle "${tmp}/r1"
    __rayrc_t_check "git-bundle：1 件、verify が通る、meta/work は空、manifest に記録" \
        eval '[[ $code -eq 0 && $(__rayrc_t_count "$sess/out") -eq 1 && -f "$sess/out/r1.bundle" ]] && __rayrc_t_clean && git bundle list-heads "$sess/out/r1.bundle" >/dev/null && grep -q "^r1.bundle	git-bundle	${tmp}/r1\$" "$sess/meta/manifest.tsv"'

    __rayrc_t_pack samerepo git-bundle "${tmp}/r1/a.txt" "${tmp}/r1/sub/b.txt" "${tmp}/r1/sub"
    __rayrc_t_check "git-bundle：同じリポジトリのファイル・フォルダ → 1 件" \
        eval '[[ $code -eq 0 && $(__rayrc_t_count "$sess/out") -eq 1 && -f "$sess/out/r1.bundle" ]]'

    __rayrc_t_pack two git-bundle "${tmp}/r1" "${tmp}/r2"
    __rayrc_t_check "git-bundle：別々のリポジトリ 2 つ → 2 件" \
        eval '[[ $code -eq 0 && -f "$sess/out/r1.bundle" && -f "$sess/out/r2.bundle" ]]'

    __rayrc_t_pack norepo git-bundle "${tmp}/plain" "${tmp}/plain/x.txt"
    __rayrc_t_check "git-bundle：リポジトリでないものだけ → 何も作らず理由を出して 1" \
        eval '[[ $code -eq 1 && $(__rayrc_t_count "$sess/out") -eq 0 && $(grep -c "飛ばします：.*（リポジトリではない）" "$log") -eq 2 ]]'

    __rayrc_t_pack mixed git-bundle "${tmp}/r1" "${tmp}/plain" "${tmp}/nonexistent"
    __rayrc_t_check "git-bundle：混在 → リポジトリ分だけ作り、1" \
        eval '[[ $code -eq 1 && $(__rayrc_t_count "$sess/out") -eq 1 && $(grep -c "飛ばします" "$log") -eq 2 ]]'

    __rayrc_t_pack emptyrepo git-bundle "${tmp}/empty" "${tmp}/r2"
    __rayrc_t_check "git-bundle：コミットの無いリポジトリは失敗して飛ばし、ほかは作る。work は空" \
        eval '[[ $code -eq 1 && $(__rayrc_t_count "$sess/out") -eq 1 && -f "$sess/out/r2.bundle" ]] && __rayrc_t_clean && grep -q "作成に失敗したので飛ばします" "$log"'

    __rayrc_t_pack dirty git-bundle "${tmp}/dirty"
    __rayrc_t_check "git-bundle：未コミットの変更 → 件数と先頭 5 件を表示し、作る" \
        eval '[[ $code -eq 0 && -f "$sess/out/dirty.bundle" ]] && grep -q "未コミットの変更：8 件（バンドルには含まれない）" "$log" && [[ $(grep -c "^    [ MA?][ MA?] " "$log") -eq 5 ]]'

    __rayrc_t_pack worktree git-bundle "${tmp}/wt"
    __rayrc_t_check "git-bundle：worktree（.git がファイル）→ リポジトリとして扱う" \
        eval '[[ -f "${tmp}/wt/.git" && $code -eq 0 && -f "$sess/out/wt.bundle" ]] && grep -q "ブランチ：wtbranch" "$log"'

    ## ---------- 名前 ----------
    __rayrc_t_pack samename git-bundle "${tmp}/p1/same" "${tmp}/p2/same"
    __rayrc_t_check "名前：別の元で同じ base → 2 つ目は <親>_<名前>" \
        eval '[[ $code -eq 0 && -f "$sess/out/same.bundle" && -f "$sess/out/p2_same.bundle" ]]'
    __rayrc_t_pack_again git-bundle "${tmp}/p1/same" "${tmp}/p2/same"
    __rayrc_t_check "名前：同じ元を押し直す → 置き換えて件数は変わらない" \
        eval '[[ $code -eq 0 && $(__rayrc_t_count "$sess/out") -eq 2 && -f "$sess/out/same.bundle" && -f "$sess/out/p2_same.bundle" ]] && [[ $(grep -c "（置き換え）" "$log") -eq 2 && $(wc -l <"$sess/meta/manifest.tsv") -eq 2 ]]'
    __rayrc_t_repo "${tmp}/p3/same"
    __rayrc_t_pack_again git-bundle "${tmp}/p3/same"
    __rayrc_t_check "名前：<親>_ も重なる → _2" \
        eval '[[ $code -eq 0 && -f "$sess/out/p3_same.bundle" ]]'
    mkdir -p "${tmp}/p4"
    __rayrc_t_repo "${tmp}/p4/p2/same"
    __rayrc_t_pack_again git-bundle "${tmp}/p4/p2/same"
    __rayrc_t_check "名前：<親>_<名前> が別の元で使用中 → <親>_<名前>_2" \
        eval '[[ $code -eq 0 && -f "$sess/out/p2_same_2.bundle" && $(__rayrc_t_count "$sess/out") -eq 4 ]]'

    ## かごで消した名前を別の元が使った後、元の方を押し直しても新しい方を消さない
    __rayrc_t_pack reuse git-bundle "${tmp}/p1/same"
    rm -f -- "${sess}/out/same.bundle"
    __rayrc_t_pack_again git-bundle "${tmp}/p2/same"
    __rayrc_t_pack_again git-bundle "${tmp}/p1/same"
    __rayrc_t_check "名前：かごで消した名前を別の元が使う → 押し直しても他方を消さない" \
        eval '[[ $code -eq 0 && $(__rayrc_t_count "$sess/out") -eq 2 && -f "$sess/out/same.bundle" && -f "$sess/out/p1_same.bundle" ]] && grep -q "^same.bundle	git-bundle	${tmp}/p2/same\$" "$sess/meta/manifest.tsv"'

    __rayrc_t_pack dotname git-bundle "${tmp}/.q1/.dotrepo" "${tmp}/.q2/dotrepo"
    __rayrc_t_check "名前：先頭の . を外す（親も）" \
        eval '[[ $code -eq 0 && -f "$sess/out/dotrepo.bundle" && -f "$sess/out/q2_dotrepo.bundle" && $(__rayrc_t_count "$sess/out") -eq 2 ]]'

    ## ---------- git-archive ----------
    local sha
    sha="$(git -C "${tmp}/r1" rev-parse --short HEAD)"
    echo untracked >"${tmp}/r1/untracked.txt"
    __rayrc_t_pack archive git-archive "${tmp}/r1" "${tmp}/r1/sub" "${tmp}/r1/sub/b.txt"
    __rayrc_t_check "git-archive：リポジトリ・サブフォルダ・ファイル → リポジトリ全体の 1 件、gzip -t が通る、work は空" \
        eval '[[ $code -eq 0 && $(__rayrc_t_count "$sess/out") -eq 1 && -f "$sess/out/r1-${sha}.tar.gz" ]] && __rayrc_t_clean && gzip -t "$sess/out/r1-${sha}.tar.gz"'
    __rayrc_t_check "git-archive：中身は <repo>-<sha>/ の下に追跡ファイルだけ（.git も未追跡も無い）" \
        eval 'diff <(printf "%s\n" "r1-${sha}/" "r1-${sha}/a.txt" "r1-${sha}/sub/" "r1-${sha}/sub/b.txt") <(tar -tzf "$sess/out/r1-${sha}.tar.gz" | sort) >/dev/null'
    __rayrc_t_check "git-archive：未コミットがあると警告" \
        eval 'grep -q "未コミットの変更：1 件（アーカイブには含まれない）" "$log"'
    rm -f -- "${tmp}/r1/untracked.txt"

    echo more >>"${tmp}/r1/a.txt"
    git -C "${tmp}/r1" commit -qam more
    __rayrc_t_pack_again git-archive "${tmp}/r1/a.txt"
    __rayrc_t_check "git-archive：コミットを足して押し直す → 古い sha が消え、新しい 1 件だけ" \
        eval '[[ $code -eq 0 && $(__rayrc_t_count "$sess/out") -eq 1 && -f "$sess/out/r1-$(git -C "${tmp}/r1" rev-parse --short HEAD).tar.gz" && ! -e "$sess/out/r1-${sha}.tar.gz" ]] && grep -q "（置き換え）" "$log"'

    __rayrc_t_pack archnorepo git-archive "${tmp}/plain" "${tmp}/empty"
    __rayrc_t_check "git-archive：リポジトリでない・コミットが無い → 飛ばして 1" \
        eval '[[ $code -eq 1 && $(__rayrc_t_count "$sess/out") -eq 0 ]] && grep -q "（リポジトリではない）" "$log" && grep -q "（コミットが無い）" "$log"'

    __rayrc_t_repo "${tmp}/lfsrepo"
    printf '*.bin filter=lfs diff=lfs merge=lfs -text\n' >"${tmp}/lfsrepo/.gitattributes"
    printf '[submodule "x"]\n\tpath = x\n\turl = ../x\n' >"${tmp}/lfsrepo/.gitmodules"
    echo big >"${tmp}/lfsrepo/big.bin"
    git -C "${tmp}/lfsrepo" -c filter.lfs.clean=cat -c filter.lfs.smudge=cat add -A
    git -C "${tmp}/lfsrepo" commit -qm lfs
    __rayrc_t_pack archlfs git-archive "${tmp}/lfsrepo"
    __rayrc_t_check "git-archive：サブモジュールと LFS があれば警告" \
        eval '[[ $code -eq 0 ]] && grep -q "サブモジュールの中身は入らない" "$log" && grep -q "filter=lfs が 1 件" "$log"'

    __rayrc_t_pack archdot git-archive "${tmp}/.q1/.dotrepo"
    __rayrc_t_check "git-archive：先頭の . を外した名前と --prefix" \
        eval '[[ $code -eq 0 ]] && f=("$sess/out/"dotrepo-*.tar.gz) && [[ -f "${f[0]}" ]] && tar -tzf "${f[0]}" | grep -q "^$(basename "${f[0]}" .tar.gz)/a.txt$"'

    ## ---------- tar / zip ----------
    mkdir -p "${tmp}/files/sp ace" "${tmp}/files/sp ace2" "${tmp}/files/.hidden" "${tmp}/files/-dash"
    echo 1 >"${tmp}/files/sp ace/f1"
    echo 2 >"${tmp}/files/sp ace2/f2"
    echo h >"${tmp}/files/.hidden/h"
    echo d >"${tmp}/files/-dash/d"
    echo e >"${tmp}/files/.env"
    echo t >"${tmp}/files/single.txt"
    ln -s single.txt "${tmp}/files/link.txt"

    local fmt ext ok
    for fmt in tar-gz tar-bz2 tar-xz zip; do
        case "$fmt" in
            tar-gz) ext=.tar.gz ;;
            tar-bz2) ext=.tar.bz2 ;;
            tar-xz) ext=.tar.xz ;;
            zip) ext=.zip ;;
        esac
        __rayrc_t_pack "$fmt" "$fmt" "${tmp}/files/sp ace" "${tmp}/files/sp ace2" "${tmp}/files/single.txt" "${tmp}/files/.hidden" "${tmp}/files/-dash"
        if [[ "$fmt" == zip ]]; then
            ok='unzip -Z1 "$sess/out/sp ace.zip" | grep -qx "sp ace/f1" && unzip -Z1 "$sess/out/hidden.zip" | grep -qx ".hidden/h"'
        else
            ok='tar -tf "$sess/out/sp ace${ext}" | grep -qx "sp ace/f1" && tar -tf "$sess/out/hidden${ext}" | grep -qx ".hidden/h"'
        fi
        __rayrc_t_check "${fmt}：空白入り 2 つ・ファイル・隠しフォルダ・- で始まる名前 → 5 件、中身は <base>/ の下、. は名前から外れる、work は空" \
            eval '[[ $code -eq 0 && $(__rayrc_t_count "$sess/out") -eq 5 && -f "$sess/out/sp ace${ext}" && -f "$sess/out/sp ace2${ext}" && -f "$sess/out/single.txt${ext}" && -f "$sess/out/hidden${ext}" && -f "$sess/out/-dash${ext}" ]] && __rayrc_t_clean && '"$ok"
    done

    __rayrc_t_pack zipagain zip "${tmp}/files/sp ace"
    echo 3 >"${tmp}/files/sp ace/f3"
    __rayrc_t_pack_again zip "${tmp}/files/sp ace"
    rm -f -- "${tmp}/files/sp ace/f3"
    __rayrc_t_pack_again zip "${tmp}/files/sp ace"
    __rayrc_t_check "zip：3 回作っても項目数が増えない（追記されない）" \
        eval '[[ $code -eq 0 && $(unzip -Z1 "$sess/out/sp ace.zip" | wc -l) -eq 2 ]]'

    __rayrc_t_session zippy
    __rayrc_t_fakebin "${tmp}/bin_nozip" zip
    log="${sess}/log"
    PATH="${tmp}/bin_nozip" LFSCP_SESSION="$sess" "${tmp}/bin_nozip/bash" "$bin" pack zip "${tmp}/files/sp ace" >"$log" 2>&1
    code=$?
    __rayrc_t_check "zip：zip が無い → python3 -m zipfile に退避" \
        eval '[[ $code -eq 0 && -f "$sess/out/sp ace.zip" ]] && unzip -Z1 "$sess/out/sp ace.zip" | grep -q "sp ace/f1"'

    __rayrc_t_session nobzip2
    __rayrc_t_fakebin "${tmp}/bin_nobzip2" bzip2
    log="${sess}/log"
    PATH="${tmp}/bin_nobzip2" LFSCP_SESSION="$sess" "${tmp}/bin_nobzip2/bash" "$bin" pack tar-bz2 "${tmp}/files/sp ace" >"$log" 2>&1
    code=$?
    __rayrc_t_check "必要なコマンドが無い（bzip2）→ 1、名前を表示、out/ は無傷" \
        eval '[[ $code -eq 1 && $(__rayrc_t_count "$sess/out") -eq 0 && $(__rayrc_t_count "$sess/meta/work") -eq 0 ]] && grep -q "必要なコマンドがない：bzip2" "$log"'

    mkdir -p "${tmp}/files/locked"
    echo 1 >"${tmp}/files/locked/ok"
    echo 2 >"${tmp}/files/locked/secret"
    __rayrc_t_pack keepold tar-gz "${tmp}/files/locked"
    chmod 000 "${tmp}/files/locked/secret"
    __rayrc_t_pack_again tar-gz "${tmp}/files/locked"
    chmod 644 "${tmp}/files/locked/secret"
    __rayrc_t_check "置き換え：2 回目の作成が失敗 → 1、1 回目の完成品が残る、work は空" \
        eval '[[ $code -eq 1 && $(__rayrc_t_count "$sess/out") -eq 1 ]] && tar -tzf "$sess/out/locked.tar.gz" | grep -qx "locked/secret" && __rayrc_t_clean && grep -q "作成に失敗したので飛ばします" "$log"'

    __rayrc_t_pack tarmissing tar-gz "${tmp}/files/nonexistent" /
    __rayrc_t_check "tar-gz：存在しないパスと / → 飛ばして 1" \
        eval '[[ $code -eq 1 && $(__rayrc_t_count "$sess/out") -eq 0 ]] && grep -q "（存在しない）" "$log" && grep -q "（/ は対象にできない）" "$log"'

    ## ---------- raw ----------
    __rayrc_t_pack raw raw "${tmp}/files/single.txt" "${tmp}/files/.env" "${tmp}/files/link.txt" "${tmp}/files/sp ace"
    __rayrc_t_check "raw：ファイルはそのまま（cmp 一致）、.env も名前そのまま、リンクは実体、フォルダは理由を出して飛ばす" \
        eval '[[ $code -eq 1 && $(__rayrc_t_count "$sess/out") -eq 3 ]] && cmp -s "$sess/out/single.txt" "${tmp}/files/single.txt" && cmp -s "$sess/out/.env" "${tmp}/files/.env" && [[ -f "$sess/out/link.txt" && ! -L "$sess/out/link.txt" ]] && grep -q "フォルダは tt で取れない" "$log" && __rayrc_t_clean'
    mkdir -p "${tmp}/other"
    echo o >"${tmp}/other/single.txt"
    echo o >"${tmp}/other/.env"
    __rayrc_t_pack_again raw "${tmp}/other/single.txt" "${tmp}/other/.env"
    __rayrc_t_check "raw：別の元で同じ名前 → <親>_<名前>（拡張子はそのまま、. も残す）" \
        eval '[[ $code -eq 0 && -f "$sess/out/other_single.txt" && -f "$sess/out/other_.env" ]]'

    ## ---------- 起動モード ----------
    ## 偽の lf：受け取った引数と環境を書き出し、FAKE_LF_PACK があればそれをかごに入れる
    cat >"${tmp}/fake-lf" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" >"${FAKE_LF_LOG}.args"
printf 'PATH=%s\nXDG_CONFIG_HOME=%s\nLFSCP_SESSION=%s\nLFSCP_SELF=%s\nTCELL=%s\n' \
    "$PATH" "$XDG_CONFIG_HOME" "$LFSCP_SESSION" "$LFSCP_SELF" "$TCELL_KEYBOARD_PROTOCOL" >"${FAKE_LF_LOG}.env"
if [[ -n "${FAKE_LF_PACK:-}" ]]; then
    "$LFSCP_SELF" pack git-bundle "$FAKE_LF_PACK"
fi
exit "${FAKE_LF_EXIT:-0}"
EOF
    chmod +x "${tmp}/fake-lf"
    __rayrc_t_launch() { # <case> <lfscp の引数...> : 端末付きで起動モードを実行する
        local c="$1" cmd q
        shift
        log="${tmp}/log_launch_$c"
        export FAKE_LF_LOG="${tmp}/fakelf_$c"
        cmd="LFSCP_LF='${tmp}/fake-lf'"
        for q in "$bin" "$@"; do
            cmd+=" '${q}'"
        done
        script -qec "$cmd" /dev/null >"$log" 2>&1 </dev/null
        code=$?
    }

    mkdir -p "/tmp/lfscp-${tag}-old" "/tmp/lfscp-${tag}-new"
    touch -d '2 days ago' "/tmp/lfscp-${tag}-old"
    __rayrc_t_launch empty -o "/tmp/lfscp-${tag}-empty" -s "${tmp}/r1"
    __rayrc_t_check "起動モード：何も作らずに抜ける → 2" \
        eval '[[ $code -eq 2 && -d "/tmp/lfscp-${tag}-empty/out" ]] && grep -q "かごが空" "$log"'
    __rayrc_t_check "起動モード：24 時間より古い自分のセッションは GC で消え、新しいものは残る" \
        eval '[[ ! -e "/tmp/lfscp-${tag}-old" && -d "/tmp/lfscp-${tag}-new" ]]'
    __rayrc_t_check "起動モード：セッションは 700、out と meta/work がある" \
        eval '[[ $(stat -c %a "/tmp/lfscp-${tag}-empty") == 700 && -d "/tmp/lfscp-${tag}-empty/meta/work" ]]'
    log="${FAKE_LF_LOG}.args"
    __rayrc_t_check "起動モード：lf に session.lfrc・go・開始フォルダを渡す" \
        eval 'diff <(printf "%s\n" -command "source '"'"'${root}/src/10_viewer/48_lfscp/session.lfrc'"'"'" -command "map go cd '"'"'/tmp/lfscp-${tag}-empty/out'"'"'" "${tmp}/r1") "$log" >/dev/null'
    log="${FAKE_LF_LOG}.env"
    __rayrc_t_check "起動モード：PATH の先頭に libs/bin、XDG・LFSCP_* を渡す" \
        eval 'grep -qx "PATH=${root}/libs/bin:.*" "$log" && grep -qx "XDG_CONFIG_HOME=${root}/libs/viewer/lf/config" "$log" && grep -qx "LFSCP_SESSION=/tmp/lfscp-${tag}-empty" "$log" && grep -qx "LFSCP_SELF=${bin}" "$log" && grep -qx "TCELL=legacy" "$log"'

    export FAKE_LF_PACK="${tmp}/r2"
    __rayrc_t_launch packed -o "/tmp/lfscp-${tag}-packed" -s "${tmp}/r1"
    unset FAKE_LF_PACK
    __rayrc_t_check "起動モード：lf の中で作る → 0、out/ に入っている" \
        eval '[[ $code -eq 0 && -f "/tmp/lfscp-${tag}-packed/out/r2.bundle" ]]'

    __rayrc_t_launch startfile -o "/tmp/lfscp-${tag}-startfile" -s "${tmp}/r1/a.txt"
    log="${FAKE_LF_LOG}.args"
    __rayrc_t_check "起動モード：-s にファイル → そのまま lf に渡す（lf が親で開いてカーソルを置く）" \
        eval '[[ $code -eq 2 ]] && [[ "$(tail -n 1 "$log")" == "${tmp}/r1/a.txt" ]]'

    __rayrc_t_launch startmissing -o "/tmp/lfscp-${tag}-startmissing" -s "${tmp}/nonexistent"
    __rayrc_t_check "起動モード：-s が存在しない → 1、セッションを作らない" \
        eval '[[ $code -eq 1 && ! -e "/tmp/lfscp-${tag}-startmissing" && ! -e "${FAKE_LF_LOG}.args" ]] && grep -q "開始の場所がない" "$log"'

    __rayrc_t_launch exists -o "/tmp/lfscp-${tag}-new" -s "${tmp}/r1"
    __rayrc_t_check "起動モード：セッションのフォルダが既にある → 1（-p を使っていない）" \
        eval '[[ $code -eq 1 && ! -e "${FAKE_LF_LOG}.args" ]] && grep -q "セッションフォルダを作れない" "$log"'

    n=0
    for i in "/tmp/lfscp-" "/tmp/lfscp-${tag}-x/y" "/tmp/lfscp-${tag}-a b" "/var/tmp/lfscp-${tag}-v" "/tmp/x/../lfscp-${tag}-dd" "tmp/lfscp-${tag}-rel"; do
        n=$((n + 1))
        __rayrc_t_launch "badpath${n}" -o "$i" -s "${tmp}/r1"
        __rayrc_t_check "起動モード：パターン外のパスを拒否（${i}）" \
            eval '[[ $code -eq 1 && ! -e "${FAKE_LF_LOG}.args" ]] && grep -q "/tmp/lfscp-<英数字" "$log"'
    done

    export FAKE_LF_EXIT=3
    __rayrc_t_launch lffail -o "/tmp/lfscp-${tag}-lffail" -s "${tmp}/r1"
    unset FAKE_LF_EXIT
    __rayrc_t_check "起動モード：lf が異常終了 → 1" \
        eval '[[ $code -eq 1 ]] && grep -q "lf が異常終了" "$log"'

    log="${tmp}/log_notty"
    LFSCP_LF="${tmp}/fake-lf" "$bin" -o "/tmp/lfscp-${tag}-notty" -s "${tmp}/r1" </dev/null >"$log" 2>&1
    code=$?
    __rayrc_t_check "起動モード：端末なし → 1、セッションを作らない" \
        eval '[[ $code -eq 1 && ! -e "/tmp/lfscp-${tag}-notty" ]] && grep -q "端末がない" "$log"'

    ## ---------- land ----------
    __rayrc_t_staging() { # <name> <files...> : /tmp/lfscp-<tag>-<name> にステージングを作る（中身はファイル名）
        local st="/tmp/lfscp-${tag}-$1" f
        shift
        rm -rf -- "$st"
        mkdir -p -- "$st"
        for f in "$@"; do
            printf '%s\n' "$f" >"${st}/${f}"
        done
    }
    __rayrc_t_land() { # <case> <land の引数...> : $code と $log を残す
        log="${tmp}/log_land_$1"
        shift
        "$bin" land "$@" >"$log" 2>&1
        code=$?
    }
    __rayrc_t_noparts() { # <dir> : 一時名 .<名前>.lfscp-part が残っていない
        local f
        for f in "$1"/.*.lfscp-part; do
            [[ -e "$f" ]] && return 1
        done
        return 0
    }

    __rayrc_t_staging land1 a.bundle "b c.tar.gz" .env
    __rayrc_t_land new -i "/tmp/lfscp-${tag}-land1" -d "${tmp}/in/deep"
    __rayrc_t_check "land：先が無ければ作り、中身が移り（空白・. で始まる名前も）、ステージングが消える" \
        eval '[[ $code -eq 0 && ! -e "/tmp/lfscp-${tag}-land1" && $(__rayrc_t_count "${tmp}/in/deep") -eq 3 ]] && [[ "$(cat "${tmp}/in/deep/b c.tar.gz")" == "b c.tar.gz" ]] && grep -qx "  a.bundle  9B" "$log" && __rayrc_t_noparts "${tmp}/in/deep"'

    __rayrc_t_staging land2 a.bundle new.zip
    __rayrc_t_land over -i "/tmp/lfscp-${tag}-land2" -d "${tmp}/in/deep/"
    __rayrc_t_check "land：同じ名前は上書きして印、新しいものは印なし" \
        eval '[[ $code -eq 0 && $(__rayrc_t_count "${tmp}/in/deep") -eq 4 ]] && grep -qx "  a.bundle  9B  上書き" "$log" && grep -qx "  new.zip  8B" "$log" && __rayrc_t_noparts "${tmp}/in/deep"'

    echo f >"${tmp}/in/afile"
    __rayrc_t_staging land3 a.bundle
    __rayrc_t_land destfile -i "/tmp/lfscp-${tag}-land3" -d "${tmp}/in/afile"
    __rayrc_t_check "land：先に同じ名前のファイル → 1、ステージングは残る" \
        eval '[[ $code -eq 1 && -f "/tmp/lfscp-${tag}-land3/a.bundle" && "$(cat "${tmp}/in/afile")" == f ]] && grep -q "先に同じ名前のファイルがある" "$log"'

    mkdir -p "${tmp}/in/dirclash/x.zip"
    __rayrc_t_staging land4 x.zip y.zip
    __rayrc_t_land dirclash -i "/tmp/lfscp-${tag}-land4" -d "${tmp}/in/dirclash"
    __rayrc_t_check "land：先に同じ名前のフォルダ → その 1 件は飛ばして 1、ほかは移す、ステージングに残る" \
        eval '[[ $code -eq 1 && -d "${tmp}/in/dirclash/x.zip" && -f "${tmp}/in/dirclash/y.zip" && -f "/tmp/lfscp-${tag}-land4/x.zip" && ! -e "/tmp/lfscp-${tag}-land4/y.zip" ]] && grep -q "飛ばします：x.zip（先に同じ名前のフォルダがある）" "$log" && __rayrc_t_noparts "${tmp}/in/dirclash"'

    n=0
    for i in "/tmp/lfscp-" "/tmp/lfscp-${tag}-x/y" "/var/tmp/lfscp-${tag}-v" "/tmp/x/../lfscp-${tag}-dd" "tmp/lfscp-${tag}-rel"; do
        n=$((n + 1))
        __rayrc_t_land "badpath${n}" -i "$i" -d "${tmp}/in/never"
        __rayrc_t_check "land：パターン外のステージングを拒否（${i}）" \
            eval '[[ $code -eq 1 && ! -e "${tmp}/in/never" ]] && grep -q "/tmp/lfscp-<英数字" "$log"'
    done

    __rayrc_t_land nostaging -i "/tmp/lfscp-${tag}-nothere" -d "${tmp}/in/never"
    __rayrc_t_check "land：ステージングが無い → 1、先を作らない" \
        eval '[[ $code -eq 1 && ! -e "${tmp}/in/never" ]] && grep -q "ステージングのフォルダがない" "$log"'

    ln -s "${tmp}/in" "/tmp/lfscp-${tag}-link"
    __rayrc_t_land link -i "/tmp/lfscp-${tag}-link" -d "${tmp}/in/never"
    __rayrc_t_check "land：ステージングがリンク → 1（辿らない）" \
        eval '[[ $code -eq 1 && ! -e "${tmp}/in/never" ]] && grep -q "ステージングのフォルダがない" "$log"'

    __rayrc_t_staging land5 a.bundle
    if chown nobody "/tmp/lfscp-${tag}-land5" 2>/dev/null; then
        __rayrc_t_land notmine -i "/tmp/lfscp-${tag}-land5" -d "${tmp}/in/never"
        __rayrc_t_check "land：他人の持ち物のステージング → 1" \
            eval '[[ $code -eq 1 && ! -e "${tmp}/in/never" ]] && grep -q "自分の持ち物ではない" "$log"'
    else
        echo "skip land：他人の持ち物のステージング（chown できない。root で走らせると試す）"
    fi

    __rayrc_t_land noargs -i "/tmp/lfscp-${tag}-land5"
    __rayrc_t_check "land：-d が無い → 1、usage" \
        eval '[[ $code -eq 1 ]] && grep -q "usage:" "$log"'

    mkdir -p "/tmp/lfscp-${tag}-gcold"
    touch -d '2 days ago' "/tmp/lfscp-${tag}-gcold"
    __rayrc_t_staging land6 z.zip
    __rayrc_t_land gc -i "/tmp/lfscp-${tag}-land6" -d "${tmp}/in/gc"
    __rayrc_t_check "land：24 時間より古い自分のセッションを GC で消す" \
        eval '[[ $code -eq 0 && ! -e "/tmp/lfscp-${tag}-gcold" ]]'

    ## ---------- その他 ----------
    log="${tmp}/log_help"
    "$bin" help >"$log" 2>&1
    code=$?
    __rayrc_t_check "help → キーの一覧" \
        eval '[[ $code -eq 0 ]] && grep -q "^  tb  git-bundle" "$log"'

    log="${tmp}/log_mode"
    git -C "$root" ls-files -s src/10_viewer/48_lfscp/lfscp >"$log" 2>&1
    __rayrc_t_check "実行ビット：48_lfscp/lfscp が 100755（無いと Windows 側は 126）" \
        eval 'grep -q "^100755 " "$log"'

    echo ""
    echo "pass: ${pass}, fail: ${fail}"
    unset -f __rayrc_t_repo __rayrc_t_session __rayrc_t_pack __rayrc_t_pack_again __rayrc_t_check \
        __rayrc_t_count __rayrc_t_clean __rayrc_t_fakebin __rayrc_t_launch \
        __rayrc_t_staging __rayrc_t_land __rayrc_t_noparts
    ((fail == 0))
}

__rayrc_test_main
__rayrc_test_rc=$?
unset -f __rayrc_test_main
exit "${__rayrc_test_rc}"
