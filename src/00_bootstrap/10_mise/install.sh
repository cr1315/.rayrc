#!/usr/bin/env bash

## mise: polyglot tool version manager. For now only the binary is installed
## (the shell integration — activate / shims — comes when we decide how to use it).
__rayrc_install() {
    __rayrc_module_common_setup

    ## the same as main.sh, so that later modules' `mise exec` during install
    ## (43_claude's aws) also writes into libs/bootstrap/mise
    export MISE_DATA_DIR="${__rayrc_data_dir}/data"
    export MISE_CONFIG_DIR="${__rayrc_data_dir}/config"
    export MISE_GLOBAL_CONFIG_FILE="${MISE_CONFIG_DIR}/config.toml"
    export MISE_CACHE_DIR="${__rayrc_data_dir}/cache"
    export MISE_STATE_DIR="${__rayrc_data_dir}/state"

    if [[ -x "${__rayrc_bin_dir}/mise" ]]; then
        return 0
    fi

    ## Official installer: picks the asset by OS / arch (glibc vs musl too) and
    ## verifies its checksum. MISE_INSTALL_PATH drops just the binary into libs/bin;
    ## it never edits shell rc files, and MISE_INSTALL_HELP=0 drops the "activate"
    ## hint. Update later with `mise self-update`.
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
