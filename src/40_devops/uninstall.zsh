#!/usr/bin/env zsh

__rayrc_uninstall() {
    __rayrc_module_common_setup
    __rayrc_source_facade uninstall
}

__rayrc_uninstall
## sub modules define & unset the same name; unlike bash, zsh warns if it's already gone
unset -f __rayrc_uninstall 2>/dev/null
