#Requires -Version 7.0
######################################################################
##
## lfscp.ps1
##   Windows の lf の中で選んだものを、その場でアーカイブ等にして「かご」（セッションの out\）に入れる。
##   上り（手元 → リモート）で使う。bash 版（同じフォルダの lfscp）の pack / help と同じ契約で、
##   キー・名前の付け方・かごの形・manifest を揃える。仕組みは Windows の流儀（PowerShell、bsdtar）。
##   lf が pwsh -NoProfile で起こすので、rayrc の関数に頼らない自己完結のスクリプトにする。
##
## usage:
##   lfscp.ps1 pack <形式> <パス>...   かごに入れる（lf のキーから呼ばれる。session.windows.lfrc）
##   lfscp.ps1 help                    キーの一覧
##
## pack の手順（bash 版と同じ）
##   1. 形式ハンドラー formats\<形式>.ps1 を読む
##   2. 必要なものを確かめる。欠けていれば out\ に触れずに 1
##   3. 元を決める（対象にできなければ理由を出して飛ばす）。同じ呼び出しの中で重複を除く（選んだ順を保つ）
##   4. 名前を決める。raw 以外は先頭の . を外す。衝突したら <親>_<名前>、その次は <親>_<名前>_2
##      同じ（形式, 元）で前に作ったものがあれば、その名前は空いているとみなす（置き換え）
##   5. 情報（未コミットの変更など）
##   6. meta\work\ に作る
##   7. 検証。NG なら作業ファイルを消して飛ばす
##   8. out\ へ移す（同じボリュームなので原子的）。古いものはここで初めて消す。manifest に記録
##   9. 結果（名前とサイズ。置き換えなら印）
##   終了コード：0 = すべて成功、1 = 1 件でも失敗
##
## 形式ハンドラーの契約（formats\<形式>.ps1。関数名は bash 版と同じ）
##   __lfscp_fmt_requires                     必要なものの名前（lib.ps1 の __lfscp_missing_requirements）
##   __lfscp_fmt_resolve <パス>               元の絶対パスを返す。対象にできなければ理由を throw
##   __lfscp_fmt_name <元>                    @(stem, ext)
##   __lfscp_fmt_info <元>                    任意。Write-Host で情報を出す
##   __lfscp_fmt_create <元> <作業ファイル>   成功なら $true
##   __lfscp_fmt_verify <作業ファイル> <元>   成功なら $true
##
## 環境変数
##   LFSCP_SESSION  セッションフォルダ（out\ と meta\work\ がある。main.ps1 の上りが設定する）
##   LFSCP_SELF     このスクリプトのフルパス（session.windows.lfrc から呼ぶため。main.ps1 が設定する）
##   LFSCP_TAR      tar.exe を差し替える（自動テスト用。普段は設定しない）
##
######################################################################

$ErrorActionPreference = 'Stop'
$script:__lfscp_ctl_dir = $PSScriptRoot

. (Join-Path $script:__lfscp_ctl_dir 'lib.ps1')

function __lfscp_usage {
    @'
usage:
  lfscp.ps1 pack <形式> <パス>...   かごに入れる
  lfscp.ps1 help                    キーの一覧
'@
}

function __lfscp_help {
    Write-Host @'
lfscp のキー（選択があればそれ、無ければカーソルの 1 件）
  ta  git-archive  HEAD のツリー（追跡ファイルのみ）→ <repo>-<sha>.tar.gz
  tb  git-bundle   全 ref の履歴 → <repo>.bundle
  tg  tar-gz       ディスク上の現物 → .tar.gz
  tj  tar-bz2      同上 → .tar.bz2
  tx  tar-xz       同上 → .tar.xz
  tz  zip          同上 → .zip
  tt  raw          ファイルそのまま（フォルダは不可）
  t?  このヘルプ
  go  かご（out\）へ移動。要らないものは :delete で消し、'' で元の場所へ戻る
  q   終了（かごの中身が送り先へ運ばれる）
'@
}

######################################################################
## pack
######################################################################

## ファイルかフォルダがあれば消す
function __lfscp_remove {
    param([string]$Path)
    if (Test-Path -LiteralPath $Path) {
        Remove-Item -LiteralPath $Path -Recurse -Force
    }
}

## 関数の出力の最後が $true か（途中で何かが出力に漏れても、成否を取り違えない）
function __lfscp_succeeded {
    param([object[]]$Result)
    return ($Result.Count -gt 0 -and $Result[-1] -eq $true)
}

## 1 件をかごに入れる。成功なら $true
function __lfscp_pack_one {
    param([string]$Format, [string]$Src)

    $out = Join-Path $env:LFSCP_SESSION 'out'
    $workDir = Join-Path $env:LFSCP_SESSION 'meta\work'

    Write-Host "== $Src"

    ## 4. 名前を決める
    $nameExt = @(__lfscp_fmt_name $Src)
    $stem = "$($nameExt[0])"
    $ext = if ($nameExt.Count -gt 1) { "$($nameExt[1])" } else { '' }
    $parent = "$([System.IO.Path]::GetFileName([System.IO.Path]::GetDirectoryName($Src)))"
    if ($Format -ne 'raw') {
        ## 展開したフォルダが隠しフォルダにならないよう、先頭の . を外す
        $stem = __lfscp_strip_dots $stem
    }
    $parent = __lfscp_strip_dots $parent
    if (-not $stem) {
        $stem = 'noname'
    }
    if (-not $parent) {
        $parent = 'root'
    }

    $old = __lfscp_manifest_lookup $Format $Src
    $final = __lfscp_pick_name $stem $ext $parent $old

    ## 5. 情報
    if (Get-Command __lfscp_fmt_info -CommandType Function -ErrorAction SilentlyContinue) {
        try {
            $null = __lfscp_fmt_info $Src
        }
        catch {
            ## 情報が出せなくても作るのは止めない
        }
    }

    ## 6. 作る（前の作業ファイルが残っていれば先に消す）
    $work = Join-Path $workDir $final
    __lfscp_remove $work
    $ok = $false
    try {
        $ok = __lfscp_succeeded @(__lfscp_fmt_create $Src $work)
    }
    catch {
        __lfscp_err "    $($_.Exception.Message)"
    }
    if (-not $ok) {
        __lfscp_remove $work
        __lfscp_err '  作成に失敗したので飛ばします'
        return $false
    }

    ## 7. 検証
    $ok = $false
    try {
        $ok = __lfscp_succeeded @(__lfscp_fmt_verify $work $Src)
    }
    catch {
        __lfscp_err "    $($_.Exception.Message)"
    }
    if (-not $ok) {
        __lfscp_remove $work
        __lfscp_err '  検証 NG（ファイルを消して飛ばします）'
        return $false
    }

    ## 8. かごへ（同じボリュームなので原子的）。古い方はここで初めて消す
    $target = Join-Path $out $final
    Move-Item -LiteralPath $work -Destination $target -Force
    if ($old -and $old -ne $final) {
        __lfscp_remove (Join-Path $out $old)
    }
    __lfscp_manifest_put $final $Format $Src

    ## 9. 結果
    $size = __lfscp_human_size (__lfscp_file_bytes $target)
    if ($old) {
        Write-Host "  $final  $size（置き換え）"
    }
    else {
        Write-Host "  $final  $size"
    }
    return $true
}

## 終了コードを返す
function __lfscp_pack {
    param([string[]]$Argv)

    if ($Argv.Count -lt 1 -or -not $Argv[0]) {
        __lfscp_err (__lfscp_usage)
        return 1
    }
    $fmt = $Argv[0]
    $paths = @($Argv | Select-Object -Skip 1)

    $session = $env:LFSCP_SESSION
    if (-not $session -or -not (Test-Path -LiteralPath (Join-Path $session 'out') -PathType Container) -or
        -not (Test-Path -LiteralPath (Join-Path $session 'meta\work') -PathType Container)) {
        __lfscp_err "LFSCP_SESSION がセッションフォルダ（out\ と meta\work\ がある）を指していない：$(if ($session) { $session } else { '（未設定）' })"
        return 1
    }
    ## 元の解決は PowerShell のカレントに依るので、セッションは絶対パスにしておく
    $env:LFSCP_SESSION = (Resolve-Path -LiteralPath $session).ProviderPath

    ## 1. 形式ハンドラー
    $fmtFile = Join-Path $script:__lfscp_ctl_dir "formats\$fmt.ps1"
    if ($fmt -cnotmatch '^[a-z0-9-]+$' -or -not (Test-Path -LiteralPath $fmtFile -PathType Leaf)) {
        __lfscp_err "知らない形式：$fmt"
        return 1
    }
    ## この関数の中で読む。ハンドラーの関数はここから呼ぶものにだけ見える
    . $fmtFile

    ## 2. 必要なもの（欠けていれば out\ には触れない）
    $missing = @(__lfscp_missing_requirements @(__lfscp_fmt_requires))
    if ($missing.Count -gt 0) {
        __lfscp_err "${fmt}：必要なものがない：$($missing -join ' ')"
        return 1
    }

    if ($paths.Count -eq 0) {
        __lfscp_err '対象がない'
        return 1
    }

    ## 3. 元を決める（理由を出して飛ばす）。同じ呼び出しの中で重複を除く（選んだ順を保つ）
    $failed = 0
    $srcs = [System.Collections.Generic.List[string]]::new()
    foreach ($p in $paths) {
        if (-not $p) {
            continue
        }
        try {
            $src = "$(@(__lfscp_fmt_resolve $p)[-1])"
            if (-not $src) {
                throw '対象にできない'
            }
        }
        catch {
            __lfscp_err "飛ばします：$p（$($_.Exception.Message)）"
            $failed = 1
            continue
        }
        if (-not ($srcs -contains $src)) {
            $srcs.Add($src)
        }
    }

    ## 4〜9. 1 件ずつ
    foreach ($src in $srcs) {
        $ok = $false
        try {
            $ok = __lfscp_succeeded @(__lfscp_pack_one $fmt $src)
        }
        catch {
            __lfscp_err "  $($_.Exception.Message)"
        }
        if (-not $ok) {
            $failed = 1
        }
    }

    return $failed
}

######################################################################

## lf の pwsh で ($env:fx -split ...) を 1 つの引数（配列）として渡されても受けられるよう、1 段平らにする
$__lfscp_argv = @($args | ForEach-Object { $_ })

## git の出力（日本語のパスなど）を UTF-8 で読む。コンソール全体の設定なので、抜けるときに戻す
##   普段は rayrc のプロファイルが既に UTF-8 にしているので、何も変わらない
$__lfscp_saved_encoding = $null
try {
    $__lfscp_saved_encoding = [Console]::OutputEncoding
    [Console]::OutputEncoding = $script:__lfscp_utf8
}
catch {
    $__lfscp_saved_encoding = $null
}

$__lfscp_rc = 0
try {
    $__lfscp_cmd = if ($__lfscp_argv.Count -gt 0) { "$($__lfscp_argv[0])" } else { '' }
    switch -CaseSensitive ($__lfscp_cmd) {
        'pack' {
            $__lfscp_rc = @(__lfscp_pack -Argv @($__lfscp_argv | Select-Object -Skip 1))[-1]
        }
        'help' {
            __lfscp_help
        }
        default {
            __lfscp_err (__lfscp_usage)
            $__lfscp_rc = 1
        }
    }
}
finally {
    if ($null -ne $__lfscp_saved_encoding) {
        try {
            [Console]::OutputEncoding = $__lfscp_saved_encoding
        }
        catch {
            ## コンソールが無いときは戻すものも無い
        }
    }
}
exit $__lfscp_rc
