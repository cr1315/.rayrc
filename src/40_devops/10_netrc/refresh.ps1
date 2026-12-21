## main.ps1 が __rayrc_run_async（core/async.ps1）で、窓の無い別プロセスに回す中身: ~/.ssh を pull してから、_netrc をつなぎ直す。
## bash / zsh の __rayrc_netrc_refresh と同じ（netrc.sh を参照）。別のプロセスなので（PowerShell には fork が無い）、
## 関数にはできず、このファイルが入口になる。-NoProfile で起動されるので、要るもの（__rayrc_resolve_exe と netrc.ps1）はここで読む。
## 失敗は、警告などの出力が 1 つでもあったかで決め、終了コードで返す
## （__rayrc_netrc_write は、失敗しても警告するだけで値を返さない）。
param(
    [Parameter(Mandatory = $true, Position = 0)][string]$MainDir,
    [Parameter(Mandatory = $true, Position = 1)][string]$DataDir
)
. "$MainDir\core\facade.ps1"
. "$PSScriptRoot\netrc.ps1"
$__rayrc_data_dir = $DataDir

$failed = $false
& {
    if (__rayrc_netrc_pull) {
        $merged = __rayrc_netrc_merge
        if ($null -ne $merged) { __rayrc_netrc_write (Join-Path $HOME '_netrc') $merged }
    }
} *>&1 | ForEach-Object { $failed = $true; $_ }
exit [int]$failed
