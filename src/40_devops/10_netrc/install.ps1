## %USERPROFILE%\_netrc を、~/.ssh 以下の *.netrc をつないだものにする（bash / zsh の netrc の Windows 版）。
## symlink ではなく、main.ps1 が起動のたびに _netrc そのものを書き直す（netrc.ps1）。
## ここでは _netrc を引き取り、最初の 1 回を書くだけ:
##   - つないだ結果が空なら（*.netrc が無い、fd が無いなど）、_netrc には触れない（今の _netrc を空で置き換えない）
##   - 引き取り済み（data dir に managed がある）なら、退避しない
##   - それ以外の _netrc は ~/.local/rayrc/backup/<data path>/_netrc へ移す。そこに既にあれば、日時を付けた名前で退避する
## 元の _netrc の中身は、結合に含めない（今のところ）。
## ps1 の uninstall はまだ無い。戻すときは、退避した _netrc を手で戻し、data dir の managed を消す。
. "$PSScriptRoot\netrc.ps1"
## ~/.ssh が git repo なら、先に同期で fast-forward する（失敗しても、今の ~/.ssh で続ける）
$null = __rayrc_netrc_pull
$__rayrc_netrc_merged = __rayrc_netrc_merge
if ([string]::IsNullOrEmpty($__rayrc_netrc_merged)) { return }

$__rayrc_netrc_file   = Join-Path $HOME '_netrc'
$__rayrc_netrc_marker = Join-Path $__rayrc_data_dir 'managed'
if (-not (Test-Path -LiteralPath $__rayrc_netrc_marker)) {
    if (Get-Item -LiteralPath $__rayrc_netrc_file -Force -ErrorAction SilentlyContinue) {
        $__rayrc_netrc_dest = Join-Path (__rayrc_backup_dir) '_netrc'
        if (Get-Item -LiteralPath $__rayrc_netrc_dest -Force -ErrorAction SilentlyContinue) {
            $__rayrc_netrc_dest += '.' + (Get-Date -Format yyyyMMdd_HHmmss)
        }
        Move-Item -LiteralPath $__rayrc_netrc_file -Destination $__rayrc_netrc_dest -ErrorAction Stop
        Write-Host "[rayrc] moved the previous $__rayrc_netrc_file to $__rayrc_netrc_dest"
    }
    New-Item -ItemType File -Path $__rayrc_netrc_marker -Force | Out-Null
}
__rayrc_netrc_write $__rayrc_netrc_file $__rayrc_netrc_merged
