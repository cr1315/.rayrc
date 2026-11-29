#!/usr/bin/env zsh

## httpie is a Python app: install it with uv tool, like pipx / poetry (same as install.sh).
## UV_TOOL_DIR / UV_TOOL_BIN_DIR are exported by 20_python/01_uv during the same install.
[[ -x "${__rayrc_bin_dir}/uv" && -n "${UV_TOOL_DIR}" ]] || { return; }

__rayrc_install() {
    __rayrc_module_common_setup

    ## same rule as pipx / poetry: look at the command in libs/bin (a brew httpie
    ## elsewhere on PATH does not count), so a broken link is installed again
    if [[ ! -x "${__rayrc_bin_dir}/http" ]]; then
        "${__rayrc_bin_dir}/uv" tool install --force --python 3.13 httpie >&/dev/null || {
            __rayrc_log_warn "failed to install httpie (uv tool install httpie)"
            return 8
        }
    fi
}

__rayrc_install
unset -f __rayrc_install
