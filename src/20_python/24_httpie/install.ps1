# httpie は uv tool で入れる（3 方言とも同じ。02_pipx / 21_poetry と同じ）。
# 置き場所（UV_TOOL_DIR / UV_TOOL_BIN_DIR）は 01_uv の install.ps1 が設定したものに従う
if (-not (Get-Command uv -CommandType Application -ErrorAction SilentlyContinue) -or -not $env:UV_TOOL_DIR) { return }

## pipx / poetry と同じく、コマンドがあるかを見る
if (-not (Get-Command http -CommandType Application -ErrorAction SilentlyContinue)) {
  uv tool install --force --python 3.13 httpie *> $null
  if ($LASTEXITCODE -ne 0) { Write-Warning "[rayrc] failed to install httpie (uv tool install httpie)" }
}
