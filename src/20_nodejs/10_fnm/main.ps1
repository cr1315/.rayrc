# Node の各バージョンは libs/nodejs/fnm に置く（bash / zsh と同じ）
# --use-on-cd: .node-version / .nvmrc / package.json に合わせてディレクトリ移動時に切り替える
# Scoop の shim を通さずに実体を起動する（__rayrc_resolve_exe を参照）
$__rayrc_fnm_exe = __rayrc_resolve_exe fnm
if ($__rayrc_fnm_exe) {
  $env:FNM_DIR = $__rayrc_data_dir
  & $__rayrc_fnm_exe env --use-on-cd --shell powershell | Out-String | Invoke-Expression
  ## 起動が遅いので無効化（fnm の起動 1 回で約 0.5 s。Windows では completion をまだ使っていない）
  # & $__rayrc_fnm_exe completions --shell powershell 2>$null | Out-String | Invoke-Expression
}
