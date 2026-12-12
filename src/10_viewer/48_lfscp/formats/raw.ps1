######################################################################
## raw（tt）：ファイルそのもの（容器なし）
##   bash 版 raw.sh と同じ契約
##   元   通常ファイルだけ。フォルダは理由を出して飛ばす（tg などで包む）
##   名前 元の名前のまま（先頭の . も残す）。衝突したときの _2 は拡張子の前に入れる
##   作成 Copy-Item（更新日時は残る）   検証 Get-FileHash で元と比べる
## 形式ハンドラーの契約は lfscp.ps1 の pack を参照
######################################################################

function __lfscp_fmt_requires {
    @()
}

function __lfscp_fmt_resolve {
    param([string]$Path)

    if (Test-Path -LiteralPath $Path -PathType Container) {
        throw 'フォルダは tt で取れない（tg などで包む）'
    }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw '通常ファイルではない（または存在しない）'
    }
    return (__lfscp_abs_path $Path)
}

## a.txt → a + .txt、.env → .env + なし、.config.json → .config + .json
function __lfscp_fmt_name {
    param([string]$Src)

    $base = [System.IO.Path]::GetFileName($Src)
    $lead = ([regex]::Match($base, '^\.*')).Value
    $rest = $base.Substring($lead.Length)
    $dot = $rest.LastIndexOf('.')
    if ($dot -ge 0) {
        return @("$lead$($rest.Substring(0, $dot))", $rest.Substring($dot))
    }
    return @($base, '')
}

function __lfscp_fmt_create {
    param([string]$Src, [string]$Work)
    Copy-Item -LiteralPath $Src -Destination $Work -Force
    return $true
}

function __lfscp_fmt_verify {
    param([string]$Work, [string]$Src)
    return ((Get-FileHash -LiteralPath $Work).Hash -eq (Get-FileHash -LiteralPath $Src).Hash)
}
