######################################################################
## tar-gz（tg）：ディスク上の現物（ファイルでもフォルダでも）を tar.gz にする
##   bash 版 tar-gz.sh と同じ契約。作るのも検証も System32 の tar.exe（bsdtar）
##   名前 <base>.tar.gz   検証 tar.exe -tf
## 形式ハンドラーの契約は lfscp.ps1 の pack を参照
######################################################################

function __lfscp_fmt_requires {
    'tar'
}

function __lfscp_fmt_resolve {
    param([string]$Path)
    return (__lfscp_path_resolve $Path)
}

function __lfscp_fmt_name {
    param([string]$Src)
    return @([System.IO.Path]::GetFileName($Src), '.tar.gz')
}

function __lfscp_fmt_create {
    param([string]$Src, [string]$Work)
    return (__lfscp_tar_create '-z' $Src $Work)
}

function __lfscp_fmt_verify {
    param([string]$Work, [string]$Src)
    return (__lfscp_tar_verify $Work)
}
