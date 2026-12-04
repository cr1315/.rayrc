#!/usr/bin/env zsh

## ~/.ssh 以下の *.netrc を、データプレーンの netrc（~/.netrc の link 先）へ、起動のたびにつなぎ直す（netrc.zsh）
__rayrc_main() {
    __rayrc_module_common_setup

    source "${__rayrc_ctl_dir}/netrc.zsh"
    __rayrc_netrc_build
    unset -f __rayrc_netrc_build
}

__rayrc_main
unset -f __rayrc_main
