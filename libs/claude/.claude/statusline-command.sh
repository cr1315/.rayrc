#!/usr/bin/env bash
# Claude Code statusLine: "<repo>: <rel path> | <used%> (<used>/<window>)"
# context_window.used_percentage is null until the session's first API response;
# context_window_size is always present, so the window size is shown regardless.
input=$(cat)

# \x1f (not tab): tab is IFS whitespace, so an empty field would collapse and shift the rest
IFS=$'\x1f' read -r cwd window_size used_pct used_tokens < <(
    printf '%s' "$input" | jq -r '[
        (.cwd // ""),
        (.context_window.context_window_size // ""),
        (.context_window.used_percentage // ""),
        (.context_window.total_input_tokens // 0)
    ] | map(tostring) | join("\u001f")'
)

# 1234 -> 1K, 1234567 -> 1M
human() {
    if [ "$1" -ge 1000000 ]; then
        printf '%sM' "$(($1 / 1000000))"
    elif [ "$1" -ge 1000 ]; then
        printf '%sK' "$(($1 / 1000))"
    else
        printf '%s' "$1"
    fi
}

git_root=$(cd "$cwd" 2>/dev/null && git rev-parse --show-toplevel 2>/dev/null)
if [ -n "$git_root" ]; then
    if [ "$cwd" = "$git_root" ]; then
        rel_path="."
    else
        rel_path="${cwd#"$git_root"/}"
    fi
    location="$(basename "$git_root"): ${rel_path}"
else
    location="${cwd}"
fi

if [ -n "$window_size" ]; then
    printf '%s | %s%% (%s/%s)' "$location" "${used_pct:---}" "$(human "${used_tokens:-0}")" "$(human "$window_size")"
else
    printf '%s' "$location"
fi
