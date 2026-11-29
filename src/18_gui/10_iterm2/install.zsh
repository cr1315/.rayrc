#!/usr/bin/env zsh

## iTerm2 (macOS): load its settings from libs/gui/iterm2/config (tracked in git) and save
## changes back there automatically. iTerm2 itself is not installed by rayrc.
##
## The keys are the ones iTerm2's Settings > General > Settings writes
## (sources/Settings/iTermPreferences.m / iTermRemotePreferences.m):
##   PrefsCustomFolder <dir> + LoadPrefsFromCustomFolder 1
##       "Load settings from a custom folder" (<dir>/com.googlecode.iterm2.plist)
##   NoSyncNeverRemindPrefsChangesLostForFile 1 + ..._selection 2
##       "Save changes: Automatically" (0 = when quitting, 1 = never, the default)
## Before switching, the current settings are exported to ~/.local/rayrc/backup/gui/iterm2/.
## Takes effect when iTerm2 starts next. Already switched = nothing to do (no new backup).
[[ "${__rayrc_facts_os_type}" == "macos" ]] || { return; }

__rayrc_install() {
    __rayrc_module_common_setup

    [[ -d /Applications/iTerm.app || -d "${HOME}/Applications/iTerm.app" ]] || return 0

    local domain="com.googlecode.iterm2"
    local folder="${__rayrc_data_dir}/config"

    if [[ "$(defaults read "${domain}" PrefsCustomFolder 2>/dev/null)" == "${folder}" &&
          "$(defaults read "${domain}" LoadPrefsFromCustomFolder 2>/dev/null)" == 1 &&
          "$(defaults read "${domain}" NoSyncNeverRemindPrefsChangesLostForFile 2>/dev/null)" == 1 &&
          "$(defaults read "${domain}" NoSyncNeverRemindPrefsChangesLostForFile_selection 2>/dev/null)" == 2 ]]; then
        return 0
    fi

    local backup=""
    ## no domain yet = iTerm2 never started: nothing to keep
    if defaults read "${domain}" >/dev/null 2>&1; then
        backup="$(__rayrc_backup_dir)" || return 8
        backup="${backup}/${domain}.$(date +%Y%m%d_%H%M%S).plist"
        defaults export "${domain}" "${backup}" || {
            __rayrc_log_warn "failed to back up the iTerm2 settings to ${backup}; left them as they are"
            return 8
        }
    fi

    defaults write "${domain}" PrefsCustomFolder -string "${folder}" &&
        defaults write "${domain}" LoadPrefsFromCustomFolder -bool true &&
        defaults write "${domain}" NoSyncNeverRemindPrefsChangesLostForFile -bool true &&
        defaults write "${domain}" NoSyncNeverRemindPrefsChangesLostForFile_selection -int 2 || {
        __rayrc_log_warn "failed to point iTerm2 at ${folder}"
        return 8
    }
    __rayrc_log_info "iTerm2 loads its settings from ${folder} when it starts next"
    [[ -n "${backup}" ]] && __rayrc_log_info "the previous settings: ${backup}"
    return 0
}

__rayrc_install
unset -f __rayrc_install
