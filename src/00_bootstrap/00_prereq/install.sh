#!/usr/bin/env bash

## What rayrc's install needs on this dialect, in one place (bash runs on Linux):
##   curl          fetch releases and official installers (core/installer.sh)
##   tar / gzip    extract the .tar.gz assets (__rayrc_install_binary)
##   git           __rayrc_cqi_downloader (git ls-remote), 10_viewer/20_git (gitstatus)
##   grep          everywhere
##   unzip         20_nodejs/10_fnm (its official installer unzips the release)
## __rayrc_require (core/installer.sh) installs what is missing with the system pm,
## or prints the command to run when it cannot (no root, no password-less sudo).
## Not run with --filter unless the filter picks it (`--filter bootstrap`).
__rayrc_install() {
    __rayrc_module_common_setup

    __rayrc_require git curl grep tar gzip unzip || return 8
}

__rayrc_install
unset -f __rayrc_install
