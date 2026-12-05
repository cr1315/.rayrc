######################################################################
## git-archive（ta）：HEAD のツリー（追跡ファイルのみ、.git なし）を tar.gz にする
##   bash 版 git-archive.sh と同じ契約。検証は gzip -t の代わりに tar.exe -tf
##   元   選んだものが属するリポジトリの最上位（フォルダ・サブフォルダ・ファイルのどれでも）
##   名前 <repo>-<短い sha>.tar.gz。中身は <repo>-<sha>/ の 1 段に包む（GitHub と同じ）
##   未コミット・未追跡、サブモジュールの中身、LFS の実体は入らない（あれば警告）
## 形式ハンドラーの契約は lfscp.ps1 の pack を参照
######################################################################

function __lfscp_fmt_requires {
    'git', 'tar'
}

function __lfscp_fmt_resolve {
    param([string]$Path)

    $top = __lfscp_resolve_repo $Path
    if (-not $top) {
        throw 'リポジトリではない'
    }
    & git -C $top rev-parse -q --verify HEAD *> $null
    if ($LASTEXITCODE -ne 0) {
        throw 'コミットが無い'
    }
    return $top
}

function __lfscp_fmt_name {
    param([string]$Src)
    $sha = "$(& git -C $Src rev-parse --short HEAD)"
    return @("$([System.IO.Path]::GetFileName($Src))-$sha", '.tar.gz')
}

function __lfscp_fmt_info {
    param([string]$Repo)

    Write-Host "  ブランチ：$(__lfscp_git_branch $Repo)"
    __lfscp_git_dirty_summary $Repo 'アーカイブ'
    & git -C $Repo cat-file -e HEAD:.gitmodules *> $null
    if ($LASTEXITCODE -eq 0) {
        Write-Host '  警告：サブモジュールの中身は入らない（.gitmodules がある）'
    }
    $n = @(& git -C $Repo ls-files -- ':(attr:filter=lfs)' 2>$null | Where-Object { $_ -ne '' }).Count
    if ($n -gt 0) {
        Write-Host "  警告：LFS の実体は入らない（ポインタだけ。filter=lfs が $n 件）"
    }
}

## --prefix は最終名から拡張子を外したもの（衝突で <親>_ が付いても、展開したフォルダ名と揃う）
function __lfscp_fmt_create {
    param([string]$Src, [string]$Work)

    $stem = [System.IO.Path]::GetFileName($Work)
    $stem = $stem.Substring(0, $stem.Length - '.tar.gz'.Length)
    ## - で始まる値は引用する（lib.ps1 の __lfscp_tar_create を参照）
    return (__lfscp_run_quiet git '-C' $Src archive '--format=tar.gz' "--prefix=$stem/" '-o' $Work HEAD)
}

function __lfscp_fmt_verify {
    param([string]$Work, [string]$Src)
    return (__lfscp_tar_verify $Work)
}
