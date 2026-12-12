#!/usr/bin/env zsh

## mise: binary only for now (same as install.sh)
__rayrc_install() {
    __rayrc_module_common_setup

    ## the same as main.zsh, for later modules' `mise exec` during install (see install.sh)
    export MISE_DATA_DIR="${__rayrc_data_dir}/data"
    export MISE_CONFIG_DIR="${__rayrc_data_dir}/config"
    export MISE_GLOBAL_CONFIG_FILE="${MISE_CONFIG_DIR}/config.toml"
    export MISE_CACHE_DIR="${__rayrc_data_dir}/cache"
    export MISE_STATE_DIR="${__rayrc_data_dir}/state"

    if [[ -x "${__rayrc_bin_dir}/mise" ]]; then
        return 0
    fi

    ## official installer (checksum-verified, never edits rc files); see install.sh
    if ! (
        set -o pipefail
        curl -fsSL https://mise.run \
            | env MISE_INSTALL_PATH="${__rayrc_bin_dir}/mise" MISE_INSTALL_HELP=0 sh
    ) >&/dev/null; then
        __rayrc_log_warn "failed to install mise"
        return 8
    fi
}

__rayrc_install
unset -f __rayrc_install
