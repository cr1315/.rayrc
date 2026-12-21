#!/usr/bin/env zsh

## ~/.ssh 以下の *.netrc を、データプレーンの netrc（~/.netrc の link 先）へ、起動のたびにつなぎ直す（netrc.zsh）。
##   1. 今の ~/.ssh から、同期で build する（20 ms ほど。veracode の main がこの ~/.netrc を読む: C9）
##   2. 対話シェルなら、~/.ssh の pull と、その後の build し直しを background に回す（ネットワークを待たない）。
##      zsh -c <command> などの非対話シェルでは、起動のたびに fetch しない
__rayrc_main() {
    __rayrc_module_common_setup

    source "${__rayrc_ctl_dir}/netrc.zsh"
    __rayrc_netrc_build
    [[ -o interactive ]] && __rayrc_netrc_refresh_async
    unset -f __rayrc_netrc_build __rayrc_netrc_pull __rayrc_netrc_refresh_async
}

__rayrc_main
unset -f __rayrc_main
