#!/usr/bin/env zsh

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
    if [[ -f "$HOME/.zshrc" ]]; then
        ## managed block and the legacy (pre-marker) lines
        __rayrc_rc_block "$HOME/.zshrc"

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
    ## dir
    local __rayrc_main_dir
    __rayrc_main_dir="$1"
    # echo "\${__rayrc_main_dir}: ${__rayrc_main_dir}"
    shift

    ## parameters
    local __rayrc_prms
    __rayrc_prms=("$@")
    # echo "\${__rayrc_prms}: '${__rayrc_prms}'"
    local __rayrc_yes_no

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

    ## uninstall では filter しないが、facade が代入するので宣言しておく
    local -a __rayrc_install_filter

    source "${__rayrc_main_dir}/core/logger.zsh"
    source "${__rayrc_main_dir}/core/facade.zsh"
    source "${__rayrc_main_dir}/core/detect.zsh"
    source "${__rayrc_main_dir}/core/installer.zsh"

    ## __rayrc_facts
    local __rayrc_facts_os_type
    local __rayrc_facts_os_distribution
    local __rayrc_package_manager
    local __rayrc_pm_update_repo

    __rayrc_determine_os_type
    unset -f __rayrc_determine_os_type

    __rayrc_determin_os_distribution
    unset -f __rayrc_determin_os_distribution
    # echo "\${__rayrc_facts_os_type}: ${__rayrc_facts_os_type}"
    # echo "\${__rayrc_facts_os_distribution}: ${__rayrc_facts_os_distribution}"
    # echo "\${__rayrc_package_manager}: ${__rayrc_package_manager}"

    __rayrc_delegate_uninstall
}

__rayrc_delegate_entry "${0:A:h}" "$@"

unset -f __rayrc_final_clear
unset -f __rayrc_delegate_uninstall
unset -f __rayrc_module_common_setup
unset -f __rayrc_source_facade __rayrc_list_modules
unset -f __rayrc_parse_args
unset -f __rayrc_sed_inplace
unset -f __rayrc_rc_block
unset -f __rayrc_install_binary __rayrc_place_binary __rayrc_cqi_downloader
unset -f __rayrc_log_info __rayrc_log_warn
unset -f __rayrc_delegate_entry
