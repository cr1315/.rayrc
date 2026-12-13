#!/usr/bin/env bash
#
# Install rayrc into a disposable environment and judge the result (CI's pass / fail).
#
#   install_check.sh <bash|zsh> [<src dir>]
#
# <src dir> (default: this repository) is copied to $HOME/.rayrc, then:
#   1. install         exit 0, no unexpected warn (stdout), no unexpected stderr
#   2. interactive     `<shell> -i` starts without unexpected stderr, every entry of libs/bin
#                      resolves to libs/bin (it is prepended to PATH), and the smoke
#                      commands are in libs/bin (or, for smoke_cmds_host_ok, left to the
#                      host's copy as install logged) and run `--version` (catches a
#                      wrong arch / libc build)
#   3. install again   the same as 1, and the rc file keeps exactly one managed block;
#                      from a caller under `set -euo pipefail`, which gets them back
#   4. uninstall       exit 0, the managed block (and legacy lines) gone, $HOME/.rayrc gone;
#                      from a strict caller too
#
# install's exit status reflects only the rc registration, not each module, so the
# modules' failures are caught by their warn lines (__rayrc_log_warn prints them yellow).
#
# DESTRUCTIVE: it overwrites $HOME/.rayrc and uninstalls at the end. It runs only when
# CI=true (GitHub Actions sets it) or RAYRC_CHECK_DISPOSABLE=1, e.g. in a container:
#   docker run --rm -e RAYRC_CHECK_DISPOSABLE=1 -v "$PWD":/work:ro rayrc-test \
#       bash /work/.ci/install_check.sh bash /work
#
# Runs on bash 3.2 (macOS /bin/bash): no mapfile, no associative arrays.
#

set -u

die() {
    echo "install_check.sh: $*" >&2
    exit 2
}

######################################################################
# known noise (extended regex, one per line); anything else fails the check
######################################################################
## warn lines of install that are expected in CI
allowed_warn='Wayland not available, skipping niri'

## stderr of install
allowed_install_stderr_bash='^\[gitstatus\] '
allowed_install_stderr_zsh='^\[gitstatus\] '

## stderr of an interactive shell without a terminal (CI has no tty)
##   bash: job control needs a tty / shell/common runs `stty -ixon`
##   zsh:  zle needs a tty
##   gitstatus fetches gitstatusd on the first start
allowed_interactive_stderr_bash='^bash: cannot set terminal process group
^bash: no job control in this shell
^stty: .*Inappropriate ioctl for device
^\[gitstatus\] '
allowed_interactive_stderr_zsh="can't change option: zle
^\[gitstatus\] "

## run `<cmd> --version` in the interactive shell (each must be in libs/bin)
smoke_cmds='aws bat delta eza fd fzf jq rg yq'
## smoke commands whose module uses a copy already on the host instead (iac/aws: a v2 on
## the GitHub ubuntu / macOS runners); out of libs/bin only when install logged
## "<cmd> ... found at <path>, not installed"
smoke_cmds_host_ok='aws'

######################################################################
# args / guard
######################################################################
[[ $# -ge 1 && $# -le 2 ]] || die "usage: install_check.sh <bash|zsh> [<src dir>]"
shell="$1"
case "${shell}" in
    bash) rc_file="${HOME}/.bashrc" ;;
    zsh) rc_file="${HOME}/.zshrc" ;;
    *) die "unsupported shell: ${shell}" ;;
esac
command -v "${shell}" >/dev/null 2>&1 || die "${shell} is not installed"

src="${2:-$(cd "$(dirname "$0")/.." && pwd -P)}"
[[ -f "${src}/install" && -d "${src}/src" ]] || die "${src} is not a rayrc tree"
src="$(cd "${src}" && pwd -P)"

if [[ "${CI:-}" != "true" && "${RAYRC_CHECK_DISPOSABLE:-}" != "1" ]]; then
    die "refusing to run outside a disposable environment (set CI=true or RAYRC_CHECK_DISPOSABLE=1)"
fi

dest="${HOME}/.rayrc"
[[ "${src}" != "${dest}" ]] || die "the source is ${dest} itself, which uninstall removes"

work="$(mktemp -d)" || die "mktemp failed"
trap 'rm -rf "${work}"' EXIT

esc="$(printf '\033')"
failures=0

######################################################################
# helpers
######################################################################
in_gha() { [[ "${GITHUB_ACTIONS:-}" == "true" ]]; }

pass() { echo "PASS: $*"; }

fail() {
    failures=$((failures + 1))
    if in_gha; then
        echo "::error title=install_check (${shell})::$*"
    else
        echo "FAIL: $*"
    fi
}

## show <title> <file>: print a log, folded in GitHub Actions
show() {
    if in_gha; then
        echo "::group::$1"
        cat "$2"
        echo "::endgroup::"
    else
        echo "----- $1 -----"
        cat "$2"
        echo "----- end of $1 -----"
    fi
}

## unexpected <file> <allowed patterns> <out>: the lines of <file> no allowed pattern matches
unexpected() {
    printf '%s\n' "$2" >"${work}/allowed"
    grep -Ev -f "${work}/allowed" "$1" | grep -v '^[[:space:]]*$' >"$3"
    [[ -s "$3" ]]
}

## warn lines (yellow) of an install log, without colors and indentation
warn_lines() {
    grep "${esc}\[33m" "$1" | sed -e "s/${esc}\[[0-9;]*m//g" -e 's/^[[:space:]]*//'
}

## block_count: the managed blocks in the rc file
block_count() {
    [[ -f "${rc_file}" ]] || { echo 0; return; }
    grep -cxF '# >>> rayrc >>>' "${rc_file}"
}

## run_phase <name> <phase file> [strict]: source .rayrc/<phase> in a fresh shell from $HOME
##   strict: the caller runs under `set -euo pipefail` (a devcontainer / CI script), and
##           a caller whose options rayrc did not hand back prints to stderr (= fails)
run_phase() {
    local name="$1"
    local phase="$2"
    local cmd="source .rayrc/${phase}"
    if [[ "${3:-}" == strict ]]; then
        cmd="set -euo pipefail; ${cmd}"
        cmd="${cmd}; [[ -o errexit && -o nounset && -o pipefail ]] || echo 'caller options not restored' >&2"
    fi
    (cd "${HOME}" && "${shell}" -c "${cmd}") \
        >"${work}/${name}.out" 2>"${work}/${name}.err"
}

## check_install <name> [strict]: steps 1 / 3 (the parts they share)
check_install() {
    local name="$1"
    local rc
    run_phase "${name}" install "${2:-}"
    rc=$?
    show "${name}: stdout" "${work}/${name}.out"
    show "${name}: stderr" "${work}/${name}.err"

    if [[ "${rc}" -eq 0 ]]; then pass "${name}: exit 0"; else fail "${name}: exit ${rc}"; fi

    warn_lines "${work}/${name}.out" >"${work}/${name}.warn"
    if unexpected "${work}/${name}.warn" "${allowed_warn}" "${work}/${name}.bad_warn"; then
        fail "${name}: unexpected warn: $(paste -sd '|' "${work}/${name}.bad_warn")"
    else
        pass "${name}: no unexpected warn"
    fi

    local allowed
    eval "allowed=\"\${allowed_install_stderr_${shell}}\""
    if unexpected "${work}/${name}.err" "${allowed}" "${work}/${name}.bad_err"; then
        fail "${name}: unexpected stderr: $(paste -sd '|' "${work}/${name}.bad_err")"
    else
        pass "${name}: no unexpected stderr"
    fi
}

######################################################################
# copy: only the files git deals with when it can tell (a work tree may hold
# this host's libs/), else everything (a fresh checkout or a tarball)
######################################################################
rm -rf "${dest}"
mkdir -p "${dest}" || die "failed to create ${dest}"
if command -v git >/dev/null 2>&1 &&
    git -c safe.directory='*' -C "${src}" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    git -c safe.directory='*' -C "${src}" ls-files -z --cached --others --exclude-standard |
        while IFS= read -r -d '' f; do
            [[ -e "${src}/${f}" || -L "${src}/${f}" ]] && printf '%s\0' "${f}"
        done |
        tar -C "${src}" --null -T - -cf - | tar -C "${dest}" -xf - ||
        die "failed to copy ${src} to ${dest}"
    ## keep .git so the copy looks like a clone (install looks at it)
    cp -a "${src}/.git" "${dest}/.git" 2>/dev/null || true
else
    cp -a "${src}/." "${dest}/" || die "failed to copy ${src} to ${dest}"
fi
echo "install_check.sh: ${shell} on $(uname -sm), user $(id -un), ${src} -> ${dest}"

######################################################################
# 1. install
######################################################################
check_install install

if [[ "$(block_count)" -eq 1 ]]; then
    pass "install: one managed block in ${rc_file}"
else
    fail "install: $(block_count) managed blocks in ${rc_file}"
fi

######################################################################
# 2. interactive shell
######################################################################
bin_dir="${dest}/libs/bin"
## the PATH lookup only (rayrc's aliases / functions may share a binary's name)
case "${shell}" in
    bash) path_of='type -P' ;;
    zsh) path_of='whence -p' ;;
esac
## one line per check: "bin <name> <resolved path>" / "ver <name> <rc> <first line>"
probe='for f in "'"${bin_dir}"'"/*; do
    [ -e "$f" ] || continue
    n="${f##*/}"
    echo "bin ${n} $('"${path_of}"' "${n}")"
done
for c in '"${smoke_cmds}"'; do
    v="$(command "$c" --version 2>&1 </dev/null)"
    echo "ver ${c} $? $(printf "%s\n" "$v" | head -n 1)"
done'
(cd "${HOME}" && "${shell}" -ic "${probe}" </dev/null) \
    >"${work}/interactive.out" 2>"${work}/interactive.err"
show "interactive: stdout" "${work}/interactive.out"
show "interactive: stderr" "${work}/interactive.err"

eval "allowed=\"\${allowed_interactive_stderr_${shell}}\""
if unexpected "${work}/interactive.err" "${allowed}" "${work}/interactive.bad_err"; then
    fail "interactive: unexpected stderr: $(paste -sd '|' "${work}/interactive.bad_err")"
else
    pass "interactive: no unexpected stderr"
fi

n_bin=0
while read -r kind name path; do
    [[ "${kind}" == "bin" ]] || continue
    n_bin=$((n_bin + 1))
    [[ "${path}" == "${bin_dir}/${name}" ]] ||
        fail "interactive: ${name} resolves to '${path}', not ${bin_dir}/${name}"
done <"${work}/interactive.out"
if [[ "${n_bin}" -gt 0 ]]; then
    pass "interactive: ${n_bin} entries of libs/bin checked"
else
    fail "interactive: libs/bin is empty, or the probe did not run"
fi

for c in ${smoke_cmds}; do
    if [[ -e "${bin_dir}/${c}" ]]; then
        :
    elif [[ " ${smoke_cmds_host_ok} " == *" ${c} "* ]] &&
        found="$(grep -o "${c} .*found at [^,]*, not installed" "${work}/install.out")"; then
        pass "interactive: ${c} is the host's, as install logged: $(printf '%s\n' "${found}" | head -n 1)"
    else
        fail "interactive: ${c} is not in libs/bin"
    fi
    line="$(grep "^ver ${c} " "${work}/interactive.out")"
    set -- ${line}
    if [[ "${3:-x}" == "0" ]]; then
        pass "interactive: ${line#ver }"
    else
        fail "interactive: ${c} --version failed: ${line#ver }"
    fi
done

######################################################################
# 3. install again (idempotency, from a strict caller)
######################################################################
check_install install2 strict

if [[ "$(block_count)" -eq 1 ]]; then
    pass "install2: still one managed block in ${rc_file}"
else
    fail "install2: $(block_count) managed blocks in ${rc_file}"
fi

######################################################################
# 4. uninstall (from a strict caller)
######################################################################
run_phase uninstall uninstall strict
rc=$?
show "uninstall: stdout" "${work}/uninstall.out"
show "uninstall: stderr" "${work}/uninstall.err"
if [[ "${rc}" -eq 0 ]]; then pass "uninstall: exit 0"; else fail "uninstall: exit ${rc}"; fi

if [[ "$(block_count)" -eq 0 ]] && ! grep -Eq '\.rayrc.*/main\.(sh|zsh)' "${rc_file}"; then
    pass "uninstall: no managed block nor legacy line in ${rc_file}"
else
    fail "uninstall: ${rc_file} still refers to rayrc"
    show "${rc_file}" "${rc_file}"
fi

if [[ -e "${dest}" ]]; then
    fail "uninstall: ${dest} is still there"
else
    pass "uninstall: ${dest} removed"
fi

######################################################################
echo ""
if [[ "${failures}" -eq 0 ]]; then
    echo "install_check.sh: ${shell}: all passed"
    exit 0
fi
echo "install_check.sh: ${shell}: ${failures} failure(s)"
exit 1
