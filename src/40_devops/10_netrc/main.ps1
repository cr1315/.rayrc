## %USERPROFILE%\_netrc へ、~/.ssh 以下の *.netrc を起動のたびにつなぎ直す（netrc.ps1）。
## install.ps1 が _netrc を引き取った印（data dir の managed）が無ければ、何もしない。
## 退避していない _netrc を上書きしないため（--filter で install を飛ばした場合など）
if (-not (Test-Path -LiteralPath (Join-Path $__rayrc_data_dir 'managed'))) { return }
. "$PSScriptRoot\netrc.ps1"
$__rayrc_netrc_merged = __rayrc_netrc_merge
if ($null -ne $__rayrc_netrc_merged) { __rayrc_netrc_write (Join-Path $HOME '_netrc') $__rayrc_netrc_merged }

## ~/.ssh が git repo なら、pull とその後のつなぎ直しを、別プロセスに回す
## （refresh.ps1。bash / zsh の __rayrc_netrc_refresh と同じ。状態は refresh.err / refresh.lock）
if (Test-Path -LiteralPath (Join-Path $HOME '.ssh\.git')) {
    __rayrc_run_async refresh (Join-Path $PSScriptRoot 'refresh.ps1') $__rayrc_main_dir $__rayrc_data_dir
}
