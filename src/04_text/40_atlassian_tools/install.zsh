#!/usr/bin/env zsh

## atc: Go 版の atlassian-tools（https://github.com/cr1315/atlassian-tools）
__rayrc_install() {
    __rayrc_module_common_setup

    case "${__rayrc_facts_os_type}-$(uname -m)" in
        linux-arm*64* | linux-aarch*64*)
            __rayrc_github_downloader \
                "cr1315/atlassian-tools" "${__rayrc_data_dir}/atc.tar.gz" \
                'linux_arm64\.tar\.gz"'
            ;;
        linux-x86_64 | linux-amd64)
            __rayrc_github_downloader \
                "cr1315/atlassian-tools" "${__rayrc_data_dir}/atc.tar.gz" \
                'linux_amd64\.tar\.gz"'
            ;;
        macos-arm* | macos-aarch*)
            __rayrc_github_downloader \
                "cr1315/atlassian-tools" "${__rayrc_data_dir}/atc.tar.gz" \
                'darwin_arm64\.tar\.gz"'
            ;;
        macos-x86_64)
            __rayrc_github_downloader \
                "cr1315/atlassian-tools" "${__rayrc_data_dir}/atc.tar.gz" \
                'darwin_amd64\.tar\.gz"'
            ;;
        *)
            __rayrc_log_warn "could not retrieve binary for ${__rayrc_package:3}.."
            return 8
            ;;
    esac

    if [[ $? -ne 0 ]]; then
        __rayrc_log_warn "failed to setup ${__rayrc_package:3}"
        return 8
    fi

    __rayrc_install_binary "${__rayrc_data_dir}/atc.tar.gz" atc || return 8
}

__rayrc_install
## unlike bash, zsh warns if it's already gone
unset -f __rayrc_install 2>/dev/null
