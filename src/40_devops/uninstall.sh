#!/usr/bin/env bash

__rayrc_uninstall() {
    __rayrc_module_common_setup
    __rayrc_source_facade uninstall
}

__rayrc_uninstall
unset -f __rayrc_uninstall
