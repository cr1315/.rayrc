#!/usr/bin/env zsh

## What rayrc's install needs on this dialect, in one place (same list as install.sh;
## on macOS all of them but git ship with the OS, and git comes with the Command Line Tools):
##   curl          fetch releases and official installers (core/installer.zsh)
##   tar / gzip    extract the .tar.gz assets (__rayrc_install_binary)
##   find          look for the binaries in an extracted asset (__rayrc_install_binary);
##                 minimal Linux images lack it (macOS ships it)
##   git           __rayrc_cqi_downloader (git ls-remote), 10_viewer/20_git (gitstatus)
##   grep          everywhere
##   unzip         20_nodejs/10_fnm (its official installer unzips the release)
## __rayrc_require (core/installer.zsh) installs what is missing with the system pm,
## or prints the command to run when it cannot (no pm, no root, no password-less sudo).
## Not run with --filter unless the filter picks it (`--filter bootstrap`).
__rayrc_install() {
    __rayrc_module_common_setup

    __rayrc_require git curl grep tar gzip find=findutils unzip || return 8
}

__rayrc_install
unset -f __rayrc_install
