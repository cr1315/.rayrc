#!/usr/bin/env zsh

## AWS CLI v2 with AWS's own installers, into libs/iac/aws; libs/bin gets only the
## aws / aws_completer symlinks. Re-running install moves rayrc's to the latest (same
## as atuin). The body is the same in install.sh but for `whence -ap` (bash: `type -ap`).
__rayrc_install() {
    __rayrc_module_common_setup

    ## an aws v2 outside libs/bin (EC2's /usr/bin/aws) is used as is: nothing to install.
    ## Not v1 (Amazon Linux 2's /usr/bin/aws): it has no bedrock commands.
    ## A copy rayrc installed earlier stays (libs/bin comes first on PATH), not updated.
    local found
    for found in ${(f)"$(whence -ap aws)"}; do
        [[ "${found}" == "${__rayrc_bin_dir}/"* ]] && continue
        if [[ "$("${found}" --version 2>&1)" == aws-cli/2.* ]]; then
            __rayrc_log_info "aws v2 found at ${found}, not installed"
            return 0
        fi
    done

    local work rc
    work="$(mktemp -d)" || return 8
    case "${__rayrc_facts_os_type}" in
        linux) __rayrc_aws_install_linux "${work}" ;;
        macos) __rayrc_aws_install_macos "${work}" ;;
        *) false ;;
    esac
    rc=$?
    rm -rf "${work}"

    if [[ "${rc}" -ne 0 ]]; then
        __rayrc_log_warn "failed to install ${__rayrc_package:3}"
        return 8
    fi
}

## The zip's aws/install puts the CLI into <-i>/v2/<version>, points <-i>/v2/current at
## it and links aws / aws_completer into <-b>. --update replaces an older version; the
## same version is skipped. It keeps the older versions, so they are removed here.
__rayrc_aws_install_linux() {
    local work="$1"

    ## glibc builds only
    if [[ "${OSTYPE}" == linux-musl* ]]; then
        __rayrc_log_warn "aws: no official build for musl (alpine / openwrt)"
        return 8
    fi

    local arch
    case "$(uname -m)" in
        x86_64) arch=x86_64 ;;
        aarch64 | arm64) arch=aarch64 ;;
        *)
            __rayrc_log_warn "aws: no official build for $(uname -m)"
            return 8
            ;;
    esac

    curl -fsSL -o "${work}/awscliv2.zip" \
        "https://awscli.amazonaws.com/awscli-exe-linux-${arch}.zip" || return 8
    unzip -q "${work}/awscliv2.zip" -d "${work}" || return 8
    "${work}/aws/install" --update \
        -i "${__rayrc_data_dir}" -b "${__rayrc_bin_dir}" >&/dev/null || return 8

    local current dir
    current="$(readlink "${__rayrc_data_dir}/v2/current")" || return 8
    for dir in "${__rayrc_data_dir}"/v2/*; do
        [[ "${dir}" == */current || "${dir}" == "${current}" ]] || rm -rf "${dir}"
    done
}

## There is no zip for macOS, only the pkg (universal). It is not run through `installer`
## but unpacked, the same way as the Linux zip: the pkg's payload is one aws-cli/ dir
## (a PyInstaller bundle), placed as libs/iac/aws/aws-cli. Without `installer`:
## - the signature is checked here (`installer` would have done it)
## - the postinstall does not run; for a non-root install all it does is write
##   install.json, written here the same way
__rayrc_aws_install_macos() {
    local work="$1"
    local payload="${work}/pkg/aws-cli.pkg/Payload/aws-cli"
    local dest="${__rayrc_data_dir}/aws-cli"

    curl -fsSL -o "${work}/AWSCLIV2.pkg" "https://awscli.amazonaws.com/AWSCLIV2.pkg" || return 8
    pkgutil --check-signature "${work}/AWSCLIV2.pkg" >&/dev/null || return 8
    pkgutil --expand-full "${work}/AWSCLIV2.pkg" "${work}/pkg" >&/dev/null || return 8
    ## the layout is AWS's, not a contract: fail instead of placing something else
    [[ -x "${payload}/aws" ]] || return 8

    rm -rf "${dest}"
    mv "${payload}" "${dest}" || return 8
    printf '{\n  "install_dir": "%s"\n}\n' "${dest}" >"${dest}/awscli/data/install.json"

    ln -snf "${dest}/aws" "${__rayrc_bin_dir}/aws"
    ln -snf "${dest}/aws_completer" "${__rayrc_bin_dir}/aws_completer"
}

__rayrc_install
unset -f __rayrc_install __rayrc_aws_install_linux __rayrc_aws_install_macos
