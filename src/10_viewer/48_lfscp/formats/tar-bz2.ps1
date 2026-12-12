######################################################################
## tar-bz2（tj。tar の -j）：ディスク上の現物を tar.bz2 にする
##   bash 版 tar-bz2.sh と同じ契約。tar.exe が bz2lib を持たなければ「必要なものがない」で止める
##   名前 <base>.tar.bz2   検証 tar.exe -tf
## 形式ハンドラーの契約は lfscp.ps1 の pack を参照
######################################################################

function __lfscp_fmt_requires {
    'tar', 'bz2lib'
}

function __lfscp_fmt_resolve {
    param([string]$Path)
    return (__lfscp_path_resolve $Path)
}

function __lfscp_fmt_name {
    param([string]$Src)
    return @([System.IO.Path]::GetFileName($Src), '.tar.bz2')
}

function __lfscp_fmt_create {
    param([string]$Src, [string]$Work)
    return (__lfscp_tar_create '-j' $Src $Work)
}

function __lfscp_fmt_verify {
    param([string]$Work, [string]$Src)
    return (__lfscp_tar_verify $Work)
}
