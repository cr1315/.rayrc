######################################################################
#
# Background jobs — bash / zsh の __rayrc_run_async（core/async.sh）と同じ意味論
#
######################################################################
# __rayrc_run_async <Name> <FilePath> [<Argument>...]
#   <FilePath>（exe か .ps1）を、窓の無い別の PowerShell で走らせる（async_child.ps1）。
#   シェルの起動を待たせず、端末に何も出さない。main.ps1 から、ネットワークを待つ処理を起動のたびに走らせるためのもの。
#   - 状態は、呼んだモジュールのデータプレーンに置く: $__rayrc_data_dir\<Name>.err / <Name>.lock
#   - 前回の <Name> が失敗していたら（<Name>.err があれば）、1 行だけ警告する
#   - 失敗 = 終了コードが 0 以外（.ps1 は exit で返す）か、例外。そのときだけ出力を <Name>.err に残し、次に成功したら消す
#   - <Name>.lock を FileShare None で開いたままにして、1 本に絞る。取れなければ何もしない。
#     プロセスが落ちれば OS が外すので、古い lock は残らない（空のファイルは残る）
# bash / zsh との違い（PowerShell には fork が無い）:
#   - シェル関数は渡せない。子は -NoProfile のまっさらな PowerShell で、親の関数も変数も持たない。
#     .ps1 を渡すなら、要るものはその .ps1 が自分で読む（netrc の refresh.ps1）
#   - 子は今と同じ PowerShell（pwsh / powershell）。CreateNoWindow なので、コンソールも Windows Terminal のタブも作らない。
#     標準入出力は pipe にしてすぐ閉じる（今のコンソールに書かないように）
#   - 引数は -File に 1 つずつ "..." で囲んで渡す。" を含む引数と、- で始まる引数
#     （async_child.ps1 の parameter の名前と読まれる）は渡せない
$__rayrc_async_child = Join-Path $PSScriptRoot 'async_child.ps1'

function __rayrc_run_async {
    param(
        [Parameter(Mandatory = $true, Position = 0)][string]$Name,
        [Parameter(Mandatory = $true, Position = 1)][string]$FilePath,
        [Parameter(ValueFromRemainingArguments = $true)][string[]]$ArgumentList = @()
    )

    $err = Join-Path $__rayrc_data_dir "$Name.err"
    if (Test-Path -LiteralPath $err) {
        Write-Warning "[rayrc] the last background $Name failed; see $err"
    }

    $childArgs = @($__rayrc_async_child, $__rayrc_data_dir, $Name, $FilePath) + @($ArgumentList)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    $psi.Arguments = '-NoProfile -NonInteractive -File ' + (($childArgs | ForEach-Object { "`"$_`"" }) -join ' ')
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    try { [Diagnostics.Process]::Start($psi).Dispose() }
    catch { Write-Warning "[rayrc] failed to start the background ${Name}: $_" }
}
