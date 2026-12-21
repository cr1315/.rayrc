#!/usr/bin/env bash

######################################################################
#
# Main
#
######################################################################
__rayrc_delegate_uninstall() {
    __rayrc_source_facade uninstall
    __rayrc_final_clear
}

######################################################################
# post main
######################################################################
__rayrc_final_clear() {
    ### after all installation completed, setup the .zshrc
    if [[ -f "$HOME/.bashrc" ]]; then
        ## managed block and the legacy (pre-marker) lines
        __rayrc_rc_block "$HOME/.bashrc"

        # use here document to add two lines
        rm -rf "${__rayrc_root_dir}"

        # "cat" $HOME/.zshrc
        echo ""
        __rayrc_log_info "all done!"
        __rayrc_log_info "we've put you back to your old environment as if you've never ever used this tool!"
    fi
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
    __rayrc_libs_dir="$(cd -- "${__rayrc_root_dir}/libs" && pwd -P)"
    # echo "\${__rayrc_root_dir}: '${__rayrc_root_dir}'"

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

    ## uninstall does not filter, but the facade assigns it (same as uninstall.zsh)
    local __rayrc_install_filter=()

    ## each core file adds the functions it defines; unset below, after this function
    __rayrc_core_fns=()
    source "${__rayrc_main_dir}/core/logger.sh"
    source "${__rayrc_main_dir}/core/facade.sh"
    source "${__rayrc_main_dir}/core/detect.sh"
    source "${__rayrc_main_dir}/core/installer.sh"
    source "${__rayrc_main_dir}/core/async.sh"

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

    __rayrc_delegate_uninstall
}

## the caller's errexit / nounset / pipefail are off while rayrc runs (see src/install.sh)
__rayrc_caller_opts=()
for __rayrc_caller_opt in errexit nounset pipefail; do
    [[ -o "${__rayrc_caller_opt}" ]] && __rayrc_caller_opts+=("${__rayrc_caller_opt}")
done
set +o errexit +o nounset +o pipefail
__rayrc_delegate_entry "$@"

unset -f __rayrc_final_clear
unset -f __rayrc_delegate_uninstall
## the ones src/core/*.sh listed (__rayrc_github_downloader stays on purpose)
unset -f "${__rayrc_core_fns[@]}"
unset __rayrc_core_fns
unset -f __rayrc_delegate_entry
for __rayrc_caller_opt in "${__rayrc_caller_opts[@]}"; do set -o "${__rayrc_caller_opt}"; done
unset __rayrc_caller_opt __rayrc_caller_opts
