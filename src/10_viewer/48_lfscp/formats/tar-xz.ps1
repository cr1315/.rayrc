######################################################################
## tar-xz（tx。tar の -J。大文字は Shift になるので x）：ディスク上の現物を tar.xz にする
##   bash 版 tar-xz.sh と同じ契約。tar.exe が liblzma を持たなければ「必要なものがない」で止める
##   名前 <base>.tar.xz   検証 tar.exe -tf
## 形式ハンドラーの契約は lfscp.ps1 の pack を参照
######################################################################

function __lfscp_fmt_requires {
    'tar', 'liblzma'
}

function __lfscp_fmt_resolve {
    param([string]$Path)
    return (__lfscp_path_resolve $Path)
}

function __lfscp_fmt_name {
    param([string]$Src)
    return @([System.IO.Path]::GetFileName($Src), '.tar.xz')
}

function __lfscp_fmt_create {
    param([string]$Src, [string]$Work)
    return (__lfscp_tar_create '-J' $Src $Work)
}

function __lfscp_fmt_verify {
    param([string]$Work, [string]$Src)
    return (__lfscp_tar_verify $Work)
}
