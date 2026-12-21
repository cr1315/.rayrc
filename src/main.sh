#!/usr/bin/env bash

######################################################################
#
# Main
#
######################################################################
__rayrc_delegate_main() {
    __rayrc_source_facade main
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
    # (cd ${__rayrc_root_dir} && git pull &>/dev/null)

    ## TODO: auto-determine "${__rayrc_parent_dir}/.rayrc_per_project/" and source its main.sh
    # local __rayrc_parent_dir
    # __rayrc_parent_dir="$(cd -- "${__rayrc_root_dir}/.." && pwd -P)"

    local __rayrc_libs_dir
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

    ## main does not filter, but the facade assigns it: declare it so it does not leak
    ## into the user's shell (same as main.zsh)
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

    __rayrc_delegate_main
}

## the caller's errexit / nounset / pipefail are off while rayrc runs (see src/install.sh)
__rayrc_caller_opts=()
for __rayrc_caller_opt in errexit nounset pipefail; do
    [[ -o "${__rayrc_caller_opt}" ]] && __rayrc_caller_opts+=("${__rayrc_caller_opt}")
done
set +o errexit +o nounset +o pipefail
__rayrc_delegate_entry "$@"

## the ones src/core/*.sh listed (__rayrc_github_downloader stays on purpose)
unset -f "${__rayrc_core_fns[@]}"
unset __rayrc_core_fns
unset -f __rayrc_delegate_main
unset -f __rayrc_delegate_entry
for __rayrc_caller_opt in "${__rayrc_caller_opts[@]}"; do set -o "${__rayrc_caller_opt}"; done
unset __rayrc_caller_opt __rayrc_caller_opts
