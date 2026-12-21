## __rayrc_run_async（core/async.ps1）が、窓の無い別プロセスで走らせる側（読み込まれる core ではなく、単体で起動されるスクリプト）。
## <Name>.lock を取って <FilePath> を走らせ、失敗したときだけ、その出力を <Name>.err に残す。
## 失敗の判定は終了コードだけ: Windows PowerShell 5.1 では、exe が stderr に何か書くだけで $? が false になるため。
param(
    [Parameter(Mandatory = $true, Position = 0)][string]$DataDir,
    [Parameter(Mandatory = $true, Position = 1)][string]$Name,
    [Parameter(Mandatory = $true, Position = 2)][string]$FilePath,
    [Parameter(ValueFromRemainingArguments = $true)][string[]]$ArgumentList = @()
)

$err = Join-Path $DataDir "$Name.err"
try { $lock = [IO.File]::Open((Join-Path $DataDir "$Name.lock"), 'OpenOrCreate', 'ReadWrite', 'None') }
catch { exit 0 }
try {
    $log = "$err.$PID"
    $global:LASTEXITCODE = 0
    try {
        & $FilePath @ArgumentList *> $log
        $ok = $LASTEXITCODE -eq 0
    }
    catch {
        $_ | Out-File -LiteralPath $log -Append
        $ok = $false
    }
    if ($ok) {
        Remove-Item -LiteralPath $log, $err -Force -ErrorAction SilentlyContinue
    }
    else {
        Move-Item -LiteralPath $log -Destination $err -Force
    }
}
finally {
    $lock.Dispose()
}
