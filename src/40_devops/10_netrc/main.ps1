## %USERPROFILE%\_netrc へ、~/.ssh 以下の *.netrc を起動のたびにつなぎ直す（netrc.ps1）。
## install.ps1 が _netrc を引き取った印（data dir の managed）が無ければ、何もしない。
## 退避していない _netrc を上書きしないため（--filter で install を飛ばした場合など）
if (-not (Test-Path -LiteralPath (Join-Path $__rayrc_data_dir 'managed'))) { return }
. "$PSScriptRoot\netrc.ps1"
$__rayrc_netrc_merged = __rayrc_netrc_merge
if ($null -ne $__rayrc_netrc_merged) { __rayrc_netrc_write (Join-Path $HOME '_netrc') $__rayrc_netrc_merged }

## ~/.ssh の pull と、その後のつなぎ直しは、別プロセスに回す（refresh.ps1。bash / zsh の __rayrc_netrc_refresh_async と同じ）
##   - 前回のそれが失敗していたら（refresh.err があれば）、1 行だけ警告する
##   - ~/.ssh\.git が無ければ、起動しない
##   - 起動するのは今と同じ PowerShell（pwsh / powershell）。CreateNoWindow で、コンソールも Windows Terminal のタブも作らない。
##     標準入出力は pipe にしてすぐ閉じる（今のコンソールに書かないように）
$__rayrc_netrc_err = Join-Path $__rayrc_data_dir 'refresh.err'
if (Test-Path -LiteralPath $__rayrc_netrc_err) {
    Write-Warning "[rayrc] the last background refresh of _netrc failed; see $__rayrc_netrc_err"
}
if (Test-Path -LiteralPath (Join-Path $HOME '.ssh\.git')) {
    $__rayrc_netrc_psi = New-Object System.Diagnostics.ProcessStartInfo
    $__rayrc_netrc_psi.FileName = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    $__rayrc_netrc_psi.Arguments = '-NoProfile -NonInteractive -File "{0}" -MainDir "{1}" -DataDir "{2}"' -f `
        (Join-Path $PSScriptRoot 'refresh.ps1'), $__rayrc_main_dir, $__rayrc_data_dir
    $__rayrc_netrc_psi.UseShellExecute = $false
    $__rayrc_netrc_psi.CreateNoWindow = $true
    $__rayrc_netrc_psi.RedirectStandardInput = $true
    $__rayrc_netrc_psi.RedirectStandardOutput = $true
    $__rayrc_netrc_psi.RedirectStandardError = $true
    try { [Diagnostics.Process]::Start($__rayrc_netrc_psi).Dispose() }
    catch { Write-Warning "[rayrc] failed to start the background refresh of _netrc: $_" }
}
