######################################################################
## git-bundle（tb）：リポジトリの全 ref の履歴を 1 ファイルの bundle にする
##   bash 版 git-bundle.sh と同じ契約
##   元   選んだものが属するリポジトリの最上位
##   名前 <repo>.bundle
##   検証 git bundle verify
## 形式ハンドラーの契約は lfscp.ps1 の pack を参照
######################################################################

function __lfscp_fmt_requires {
    'git'
}

function __lfscp_fmt_resolve {
    param([string]$Path)

    $top = __lfscp_resolve_repo $Path
    if (-not $top) {
        throw 'リポジトリではない'
    }
    return $top
}

function __lfscp_fmt_name {
    param([string]$Src)
    return @([System.IO.Path]::GetFileName($Src), '.bundle')
}

function __lfscp_fmt_info {
    param([string]$Repo)
    Write-Host "  ブランチ：$(__lfscp_git_branch $Repo)"
    __lfscp_git_dirty_summary $Repo 'バンドル'
}

## コミットが 1 つもないリポジトリは、空のバンドルを作れないのでここで失敗する
function __lfscp_fmt_create {
    param([string]$Src, [string]$Work)
    ## - で始まる値は引用する（lib.ps1 の __lfscp_tar_create を参照）
    return (__lfscp_run_quiet git '-C' $Src bundle create $Work '--all')
}

## verify はリポジトリの中で動かす必要があるので、元を使う
function __lfscp_fmt_verify {
    param([string]$Work, [string]$Src)
    return (__lfscp_run_quiet git '-C' $Src bundle verify $Work)
}
