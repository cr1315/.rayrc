## main.ps1 が、窓の無い別プロセスで走らせる: ~/.ssh を pull してから、_netrc をつなぎ直す（シェルの起動は待たない）。
## bash / zsh の __rayrc_netrc_refresh_async の、background 側と同じ（netrc.sh を参照）。違いは:
##   - lock: refresh.lock を FileShare None で開いたままにする。プロセスが落ちれば OS が外すので、古い lock は残らない。
##     開けなければ（別のセッションが走らせている）、何もしない
##   - 失敗の判定: 警告などの出力が 1 つでもあったか（__rayrc_netrc_write は、失敗しても警告するだけで値を返さない）
## -NoProfile で起動されるので、要るもの（__rayrc_resolve_exe と netrc.ps1）はここで読む。
param(
    [Parameter(Mandatory = $true)][string]$MainDir,
    [Parameter(Mandatory = $true)][string]$DataDir
)
. "$MainDir\core\facade.ps1"
. "$PSScriptRoot\netrc.ps1"
$__rayrc_data_dir = $DataDir

$err = Join-Path $DataDir 'refresh.err'
try { $lock = [IO.File]::Open((Join-Path $DataDir 'refresh.lock'), 'OpenOrCreate', 'ReadWrite', 'None') }
catch { exit 0 }
try {
    $log = "$err.$PID"
    & {
        if (__rayrc_netrc_pull) {
            $merged = __rayrc_netrc_merge
            if ($null -ne $merged) { __rayrc_netrc_write (Join-Path $HOME '_netrc') $merged }
        }
    } *> $log
    if ((Get-Item -LiteralPath $log).Length -gt 0) {
        Move-Item -LiteralPath $log -Destination $err -Force
    }
    else {
        Remove-Item -LiteralPath $log, $err -Force -ErrorAction SilentlyContinue
    }
}
finally {
    $lock.Dispose()
}
