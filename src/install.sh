#!/usr/bin/env bash

## THERE IS NO REASON TO WRITE UGLY CODE!!!
## Yes, coding is hard, as we all know! -> It's why we call good code an artifact!

######################################################################
#
# Main
#
######################################################################
__rayrc_delegate_install() {
    echo ""
    __rayrc_source_facade install
    __rayrc_bootstrap_rc
}

######################################################################
# pre main
######################################################################
## TODO(remove after 2027-Q2): bash/ zsh/ powershell/ were merged into src/.
## After `git pull` on an existing host, those dirs keep only untracked leftovers
## (generated files, empty dirs). Remove one only when git says it has no tracked
## files, and only when .rayrc itself is the repository (not a tarball, and not a
## sub dir of some other repo such as a dotfiles repo, where ls-files is empty too).
__rayrc_cleanup_legacy_ctl() {
    command -v git >/dev/null 2>&1 || return 0

    local toplevel
    toplevel="$(git -C "${__rayrc_root_dir}" rev-parse --show-toplevel 2>/dev/null)" || return 0
    [[ "$(cd -- "${toplevel}" && pwd -P)" == "${__rayrc_root_dir}" ]] || return 0

    local old tracked
    for old in bash zsh powershell; do
        [[ -d "${__rayrc_root_dir}/${old}" ]] || continue
        tracked="$(git -C "${__rayrc_root_dir}" ls-files -- "${old}")" || continue
        [[ -z "${tracked}" ]] || continue

        rm -rf "${__rayrc_root_dir:?}/${old}"
        __rayrc_log_info "removed the old control plane dir ${old}/ (merged into src/)"
    done
}

######################################################################
# --fzf
######################################################################
## __rayrc_fzf_candidates <dir> <label prefix> <filter prefix>
##   Walks the install tree with the facade's own rule (__rayrc_list_modules, and
##   descends only into a delegate, i.e. an install.sh that calls the facade) and
##   prints "<label>\t<--filter value>" in load order. A group is a candidate too
##   (picking it installs the whole group).
__rayrc_fzf_candidates() {
    local dir="$1"
    local label="$2"
    local filter="$3"

    local name
    for name in $(__rayrc_list_modules "${dir}" install); do
        printf '%s\t%s\n' "${label}${name:3}" "${filter}${name}"
        if grep -q '__rayrc_source_facade' "${dir}/${name}/install.sh"; then
            __rayrc_fzf_candidates "${dir}/${name}" "${label}${name:3}/" "${filter}${name},"
        fi
    done
}

## __rayrc_fzf_pick_filter
##   Lets the user pick one candidate with fzf and puts it into __rayrc_install_filter.
##   The tokens are the full directory names (04_text,10_bat), matched by the facade
##   as substrings just like a hand-written --filter.
##   0: picked / 1: left without picking (Esc, Ctrl-C) / 8: no fzf
__rayrc_fzf_pick_filter() {
    ## libs/bin is not on PATH yet when install runs in a fresh shell
    local fzf
    if [[ -x "${__rayrc_bin_dir}/fzf" ]]; then
        fzf="${__rayrc_bin_dir}/fzf"
    else
        fzf="$(type -P fzf)"
    fi
    if [[ -z "${fzf}" ]]; then
        __rayrc_log_warn "--fzf needs fzf, which is not installed yet. install it first, then retry:"
        __rayrc_log_warn "    source ./install --filter viewer,fzf    (or everything: source ./install)"
        return 8
    fi

    local picked rc
    picked="$(__rayrc_fzf_candidates "${__rayrc_main_dir}" "" "" |
        "${fzf}" --delimiter=$'\t' --with-nth=1 --no-multi \
            --height=50% --layout=reverse \
            --prompt='rayrc install> ' --header='pick a module or a group to (re)install')"
    rc=$?
    ## fzf: 1 = no match, 130 = Esc / Ctrl-C, 2 = error (e.g. no terminal)
    case "${rc}" in
    0) ;;
    1 | 130) return 1 ;;
    *)
        __rayrc_log_warn "fzf failed (exit ${rc})"
        return 8
        ;;
    esac
    [[ -n "${picked}" ]] || return 1

    picked="${picked#*$'\t'}"
    __rayrc_install_filter=(${picked//,/ })
    __rayrc_log_info "--filter ${picked}"
}

######################################################################
# post main
######################################################################
__rayrc_bootstrap_rc() {
    ### after all installation completed, register main.sh in the .bashrc (managed block)
    [[ -f "$HOME/.bashrc" ]] || : >"$HOME/.bashrc"
    if ! __rayrc_rc_block "$HOME/.bashrc" \
        "[[ -f \"${__rayrc_main_dir}/main.sh\" ]] && source \"${__rayrc_main_dir}/main.sh\""; then
        __rayrc_log_warn "failed to register .rayrc in $HOME/.bashrc"
        return 8
    fi

    echo ""
    __rayrc_log_info "all done!"
    __rayrc_log_info "please logout & login again to enjoy your new shell environment!"
    echo ""
}

######################################################################
#
# Entry
#
######################################################################
## pre main
__rayrc_delegate_entry() {
    ## parameters
    local __rayrc_prms
    __rayrc_prms=("$@")
    local __rayrc_yes_no

    ## dir
    local __rayrc_main_dir
    __rayrc_main_dir="$(cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
    # echo "\${__rayrc_main_dir}: ${__rayrc_main_dir}"

    local __rayrc_root_dir
    __rayrc_root_dir="$(cd -- "${__rayrc_main_dir}/.." && pwd -P)"
    local __rayrc_libs_dir
    ## maybe someone will install .rayrc to / ???
    __rayrc_libs_dir="$(cd -- "${__rayrc_root_dir}/libs" && pwd -P)"

    local __rayrc_bin_dir
    __rayrc_bin_dir="${__rayrc_libs_dir}/bin"
    # echo "\${__rayrc_bin_dir}: ${__rayrc_bin_dir}"
    if [[ ! -d "${__rayrc_bin_dir}" ]]; then
        mkdir -p "${__rayrc_bin_dir}"
    fi

    local __rayrc_ctl_dir
    local __rayrc_data_dir

    ## for packages
    local __rayrc_package

    ## each core file adds the functions it defines; __rayrc_install_finish unsets them
    ## (a global, since the finish runs after this function has returned)
    __rayrc_core_fns=()
    source "${__rayrc_main_dir}/core/logger.sh"
    source "${__rayrc_main_dir}/core/facade.sh"
    source "${__rayrc_main_dir}/core/detect.sh"
    source "${__rayrc_main_dir}/core/installer.sh"
    source "${__rayrc_main_dir}/core/async.sh"

    __rayrc_cleanup_legacy_ctl

    local __rayrc_install_filter=()
    local __rayrc_install_fzf=false

    ## __rayrc_facts
    local __rayrc_facts_os_type
    local __rayrc_facts_os_distribution
    local __rayrc_package_manager
    local __rayrc_pm_update_repo
    local __rayrc_pm_install

    __rayrc_determine_os_type
    __rayrc_determin_os_distribution
    # echo "\${__rayrc_facts_os_type}: ${__rayrc_facts_os_type}"
    # echo "\${__rayrc_facts_os_distribution}: ${__rayrc_facts_os_distribution}"
    # echo "\${__rayrc_package_manager}: ${__rayrc_package_manager}"

    ## an early return from here on leaves nothing behind: __rayrc_install_finish
    ## runs after this function whatever it returns
    __rayrc_parse_args || return 8
    if [[ "${__rayrc_install_fzf}" == true ]]; then
        echo ""
        __rayrc_fzf_pick_filter
        case $? in
        0) ;;
        1)
            __rayrc_log_info "nothing picked, nothing installed"
            return 0
            ;;
        *) return 8 ;;
        esac
    fi

    __rayrc_delegate_install
}

## `source ./install` returns the status of its last command, so the cleanup
## hands the entry's status through (a variable would stay in the user's shell).
## The core functions are the ones src/core/*.sh listed in __rayrc_core_fns.
__rayrc_install_finish() {
    unset -f "${__rayrc_core_fns[@]}"
    unset __rayrc_core_fns
    unset -f __rayrc_cleanup_legacy_ctl
    unset -f __rayrc_fzf_candidates __rayrc_fzf_pick_filter
    unset -f __rayrc_bootstrap_rc
    unset -f __rayrc_delegate_install
    unset -f __rayrc_delegate_entry
    unset -f __rayrc_install_finish
    for __rayrc_caller_opt in "${__rayrc_caller_opts[@]}"; do set -o "${__rayrc_caller_opt}"; done
    unset __rayrc_caller_opt __rayrc_caller_opts
    return "$1"
}

## rayrc is sourced, so it runs under the caller's shell options. A caller under
## `set -euo pipefail` (a devcontainer / CI script) would abort on the first unset
## variable or non-zero test, so the entry runs with those three off and the finish
## hands the caller's back. Only these three: the modules' own options (shopt, set -o vi) stay.
## Not `$(shopt -po ...)`: bash clears -e in a command substitution, so errexit would read off.
__rayrc_caller_opts=()
for __rayrc_caller_opt in errexit nounset pipefail; do
    [[ -o "${__rayrc_caller_opt}" ]] && __rayrc_caller_opts+=("${__rayrc_caller_opt}")
done
set +o errexit +o nounset +o pipefail
__rayrc_delegate_entry "$@"
__rayrc_install_finish $?
