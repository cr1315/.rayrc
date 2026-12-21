#!/usr/bin/env zsh

## temporary workaround (same as main.sh): the Claude Code VSCode extension's webview CSP lacks
## `font-src data:`, so the icons in the edited-file view don't render. Patch the latest installed
## extension once. Remove once fixed upstream.
# __rayrc_patch_vscode_claude_csp() {
#     local font_src_re='font-src \$\{[A-Za-z_$]+\.cspSource\}'
#     local ext_root ext_js
#     local -a ext_dirs

#     for ext_root in "${HOME}/.vscode-server/extensions" "${HOME}/.vscode/extensions"; do
#         ## (n): numeric sort, so 2.10 comes after 2.9 (bash uses `sort -V`)
#         ext_dirs=("${ext_root}"/anthropic.claude-code-*(N/n))
#         (( ${#ext_dirs} )) || continue
#         ext_js="${ext_dirs[-1]}/extension.js"
#         [[ -w "${ext_js}" ]] || continue

#         ## already patched
#         grep -qE "${font_src_re} data:" "${ext_js}" && continue

#         if ! grep -qE "${font_src_re}" "${ext_js}"; then
#             echo "  .rayrc: font-src not found in ${ext_js}; CSP patch skipped (maybe no longer needed)"
#             continue
#         fi

#         ## -i.bak (suffix attached) works with both GNU and BSD sed
#         if sed -i.bak -E "s/(${font_src_re})/\1 data:/" "${ext_js}"; then
#             echo "  .rayrc: patched font-src CSP in ${ext_js} (reload the VSCode window)"
#         else
#             echo "  .rayrc: failed to patch font-src CSP in ${ext_js}"
#         fi
#     done
# }
# __rayrc_patch_vscode_claude_csp
# unset -f __rayrc_patch_vscode_claude_csp

command -v claude >/dev/null 2>&1 || { return; }

__rayrc_main() {
    __rayrc_module_common_setup

    ## use_bedrock is created by install.zsh; ~/.use_bedrock is a manual override
    ## the model too, only with Bedrock (see main.sh)
    if [[ -e "${__rayrc_data_dir}/use_bedrock" || -e "${HOME}/.use_bedrock" ]]; then
        export CLAUDE_CODE_USE_BEDROCK=1
        export ANTHROPIC_MODEL='global.anthropic.claude-opus-5-5[1m]'
    fi

    ## claude update を、対話シェルの起動のたびに background で（main.sh を参照）
    [[ -o interactive ]] && __rayrc_run_async update claude update
}

__rayrc_main
unset -f __rayrc_main
