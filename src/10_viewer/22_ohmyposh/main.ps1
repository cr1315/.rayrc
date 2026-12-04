# repo 管理のテーマを直接指定する（$env:POSH_THEMES_PATH には依存しない）
$ompConfig = Join-Path $__rayrc_data_dir 'config\catppuccin.omp.json'

# install より先にプロファイルが読まれても、エラーにせず素のプロンプトのまま進む
# Scoop の shim を通さずに実体を起動する（__rayrc_resolve_exe を参照）
$__rayrc_ohmyposh_exe = __rayrc_resolve_exe oh-my-posh
if ($__rayrc_ohmyposh_exe -and (Test-Path $ompConfig)) {
    & ([ScriptBlock]::Create((& $__rayrc_ohmyposh_exe init pwsh --config $ompConfig --print) -join "`n"))
}
Remove-Variable ompConfig
