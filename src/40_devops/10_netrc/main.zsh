#!/usr/bin/env zsh

## ~/.ssh 以下の *.netrc を、データプレーンの netrc（~/.netrc の link 先）へ、起動のたびにつなぎ直す（netrc.zsh）。
##   1. 今の ~/.ssh から、同期で build する（20 ms ほど。veracode の main がこの ~/.netrc を読む: C9）
##   2. 対話シェルで ~/.ssh が git repo なら、~/.ssh の pull と、その後の build し直しを background に回す
##      （__rayrc_netrc_refresh。状態は refresh.err / refresh.lock）。
##      zsh -c <command> などの非対話シェルでは、起動のたびに fetch しない
__rayrc_main() {
    __rayrc_module_common_setup

    source "${__rayrc_ctl_dir}/netrc.zsh"
    __rayrc_netrc_build
    [[ -o interactive && -e "${HOME}/.ssh/.git" ]] && __rayrc_run_async refresh __rayrc_netrc_refresh
    unset -f __rayrc_netrc_build __rayrc_netrc_pull __rayrc_netrc_refresh
}

__rayrc_main
unset -f __rayrc_main
