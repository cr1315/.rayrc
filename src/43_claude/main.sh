#!/usr/bin/env bash

## temporary workaround: the Claude Code VSCode extension's webview CSP lacks `font-src data:`,
## so the icons in the edited-file view don't render. Patch the latest installed extension once.
## Remove once fixed upstream.
# __rayrc_patch_vscode_claude_csp() {
#     local -r font_src_re='font-src \$\{[A-Za-z_$]+\.cspSource\}'
#     local ext_root ext_dir ext_js

#     for ext_root in "${HOME}/.vscode-server/extensions" "${HOME}/.vscode/extensions"; do
#         ext_dir="$(ls -1d "${ext_root}"/anthropic.claude-code-*/ 2>/dev/null | sort -V | tail -n 1)"
#         [[ -n "${ext_dir}" ]] || continue
#         ext_js="${ext_dir%/}/extension.js"
#         [[ -w "${ext_js}" ]] || continue

#         ## already patched
#         grep -qE "${font_src_re} data:" "${ext_js}" && continue

#         if ! grep -qE "${font_src_re}" "${ext_js}"; then
#             echo "  .rayrc: font-src not found in ${ext_js}; CSP patch skipped (maybe no longer needed)"
#             continue
#         fi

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

    ## use_bedrock is created by install.sh; ~/.use_bedrock is a manual override
    ## The model is set here, only with Bedrock, not by "model" in settings.json: a Bedrock ID is
    ## invalid elsewhere, and /model rewrites that key. ANTHROPIC_MODEL outranks it at startup.
    if [[ -e "${__rayrc_data_dir}/use_bedrock" || -e "${HOME}/.use_bedrock" ]]; then
        export CLAUDE_CODE_USE_BEDROCK=1
        export ANTHROPIC_MODEL='global.anthropic.claude-opus-5-5[1m]'
    fi

    ## claude update を、対話シェルの起動のたびに background で（__rayrc_run_async。状態は update.err / update.lock）。
    ## 最新のときでも 0.35 s ほどかかり、毎回 3 行出すので、待たず、端末にも出さない。
    ## claude は起動したときにも自分で更新するが、ここで先に済ませておけば、起動した時点で最新になっている
    [[ $- == *i* ]] && __rayrc_run_async update claude update
}

__rayrc_main
unset -f __rayrc_main
