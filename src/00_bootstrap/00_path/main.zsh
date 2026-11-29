#!/usr/bin/env zsh

__rayrc_main() {
    __rayrc_module_common_setup

    ## __rayrc_bin_dir (libs/bin) is defined and created by the entry (src/main.zsh)
    # prepend our absolute bin path to $PATH
    if [[ ! "$PATH" == *"${__rayrc_bin_dir}"* ]]; then
        export PATH="${__rayrc_bin_dir}${PATH:+:${PATH}}"
    fi
}

__rayrc_main
unset -f __rayrc_main
