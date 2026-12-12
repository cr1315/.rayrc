######################################################################
## zip（tz）：ディスク上の現物を zip にする
##   bash 版 zip.sh と同じ契約。作るのも検証も System32 の tar.exe（bsdtar の --format zip）
##   名前 <base>.zip   検証 tar.exe -tf
##   zip:hdrcharset=UTF-8：付けないと bsdtar は名前を ANSI コードページ（日本語なら CP932）で書き、
##   UTF-8 の印も立てないので、Linux の unzip で日本語名が化ける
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
    return @([System.IO.Path]::GetFileName($Src), '.zip')
}

function __lfscp_fmt_create {
    param([string]$Src, [string]$Work)
    ## - で始まる値は引用する（lib.ps1 の __lfscp_tar_create を参照）
    return (__lfscp_run_quiet (__lfscp_tar) '--format' 'zip' '--options' 'zip:hdrcharset=UTF-8' '-c' '-f' $Work `
            '-C' ([System.IO.Path]::GetDirectoryName($Src)) '--' ([System.IO.Path]::GetFileName($Src)))
}

function __lfscp_fmt_verify {
    param([string]$Work, [string]$Src)
    return (__lfscp_tar_verify $Work)
}
