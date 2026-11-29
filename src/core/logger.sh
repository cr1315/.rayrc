#!/usr/bin/env bash

######################################################################
#
# Logging
#
######################################################################
__rayrc_log_info() {
    local depth=0
    local f
    for f in "${FUNCNAME[@]}"; do
        [[ "$f" == "__rayrc_source_facade" ]] && (( depth++ ))
    done
    printf '%*s.rayrc: %s\n' $(( depth * 2 )) '' "$1"
}

__rayrc_log_warn() {
    local depth=0
    local f
    for f in "${FUNCNAME[@]}"; do
        [[ "$f" == "__rayrc_source_facade" ]] && (( depth++ ))
    done
    printf '%*s.rayrc: \033[33m%s\033[0m\n' $(( depth * 2 )) '' "$1"
}

## the entry unsets these at its end (src/{install,main,uninstall}.sh)
__rayrc_core_fns+=(__rayrc_log_info __rayrc_log_warn)
