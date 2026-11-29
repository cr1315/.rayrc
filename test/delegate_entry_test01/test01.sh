#!/usr/bin/env bash
## Moved from the "Tests" section of src/common.sh (kept as a backup only).
## Never called: __rayrc_global_vars is not defined anywhere, so this does not run as is.

######################################################################
#
# Tests
#
######################################################################
__rayrc_delegate_entry_test01() {
    __rayrc_global_vars "$@"
    echo "\${__rayrc_main_dir}/\${__rayrc_package}: ${__rayrc_main_dir}/${__rayrc_package}"
}
# __rayrc_delegate_entry_test01
unset -f __rayrc_delegate_entry_test01
