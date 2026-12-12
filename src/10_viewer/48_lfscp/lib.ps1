######################################################################
##
## lfscp.ps1 の共通部品（lfscp.ps1 から dot-source される。形式ハンドラーからも使う）
##   bash 版の lib.sh と同じ役割：名前付け・manifest・リポジトリの割り出し・サイズ表記・
##   未コミットの要約・tar で包む部分。契約は lib.sh に合わせ、仕組みは Windows の流儀にする
##
## 注意
##   - バイナリを PowerShell のパイプやリダイレクトに通さない（5.1 は UTF-16 にして壊す）。
##     git は -o、tar は -f で直接ファイルに書かせる
##   - 外部コマンドの成否は $LASTEXITCODE で見る（$ErrorActionPreference は native の失敗では止まらない）
##   - tar は System32 の bsdtar をフルパスで呼ぶ。PATH の先頭に Git for Windows や Scoop の
##     GNU tar がいると、C:\x.tar.gz を「ホスト C」と読んで失敗する
##
######################################################################

$script:__lfscp_utf8 = [System.Text.UTF8Encoding]::new($false)

## メッセージを標準エラーへ（bash 版の >&2 と揃える）
function __lfscp_err {
    param([string]$Message)
    [Console]::Error.WriteLine($Message)
}

## tar.exe（bsdtar）のフルパス。LFSCP_TAR は自動テスト用の差し替え
function __lfscp_tar {
    if ($env:LFSCP_TAR) {
        return $env:LFSCP_TAR
    }
    return (Join-Path $env:SystemRoot 'System32\tar.exe')
}

## 形式が必要とするものの中で、欠けているものを表示用の名前で返す
##   tar      System32 の tar.exe があること
##   bz2lib   tar.exe が bzip2 を扱えること（tar.exe --version に出る）
##   liblzma  tar.exe が xz を扱えること
##   それ以外 その名前のコマンドがあること
function __lfscp_missing_requirements {
    param([string[]]$Names)

    $missing = @()
    $version = $null
    foreach ($name in $Names) {
        switch ($name) {
            'tar' {
                if (-not (Test-Path -LiteralPath (__lfscp_tar) -PathType Leaf)) {
                    $missing += "tar.exe（$(__lfscp_tar)）"
                }
            }
            { $_ -in 'bz2lib', 'liblzma' } {
                if ($null -eq $version) {
                    $version = ''
                    if (Test-Path -LiteralPath (__lfscp_tar) -PathType Leaf) {
                        $version = "$(& (__lfscp_tar) --version 2>$null)"
                    }
                }
                if ($version -notmatch "\b$name/") {
                    $missing += "$name（tar.exe）"
                }
            }
            default {
                if (-not (Get-Command -CommandType Application $name -ErrorAction SilentlyContinue)) {
                    $missing += $name
                }
            }
        }
    }
    return $missing
}

## バイト数を 12.3MB のような表記にする（小数点は常に .）
function __lfscp_human_size {
    param([long]$Bytes)

    $units = 'B', 'KB', 'MB', 'GB', 'TB'
    $v = [double]$Bytes
    $i = 0
    while ($v -ge 1024 -and $i -lt 4) {
        $v /= 1024
        $i++
    }
    if ($i -eq 0) {
        return "${Bytes}B"
    }
    return [string]::Format([cultureinfo]::InvariantCulture, '{0:0.0}{1}', $v, $units[$i])
}

## ファイルのサイズ（バイト）
function __lfscp_file_bytes {
    param([string]$Path)
    return (Get-Item -LiteralPath $Path -Force).Length
}

## パスを絶対パスにする（PowerShell のカレントから解く。~ も解く）。末尾の \ は外す（C:\ は残す）
##   bash 版と違い、リンクは解かない
function __lfscp_abs_path {
    param([string]$Path)

    $p = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $p = [System.IO.Path]::GetFullPath($p)
    $root = [System.IO.Path]::GetPathRoot($p)
    while ($p.Length -gt $root.Length -and ($p.EndsWith('\') -or $p.EndsWith('/'))) {
        $p = $p.Substring(0, $p.Length - 1)
    }
    return $p
}

## パスからリポジトリの最上位を割り出して返す。リポジトリでなければ $null
function __lfscp_resolve_repo {
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        return $null
    }
    $p = __lfscp_abs_path $Path

    ## 直下に .git がある（worktree やサブモジュールの .git ファイルも含む）
    if ((Test-Path -LiteralPath $p -PathType Container) -and (Test-Path -LiteralPath (Join-Path $p '.git'))) {
        return $p
    }

    $d = if (Test-Path -LiteralPath $p -PathType Container) { $p } else { [System.IO.Path]::GetDirectoryName($p) }
    $top = & git -C $d rev-parse --show-toplevel 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $top) {
        return $null
    }
    ## git は C:/x/y の形で返すので、\ に揃える
    return (__lfscp_abs_path "$top")
}

## ブランチ名（detached HEAD なら短い sha）
function __lfscp_git_branch {
    param([string]$Repo)

    $branch = "$(& git -C $Repo branch --show-current 2>$null)"
    if (-not $branch) {
        $branch = "$(& git -C $Repo rev-parse --short HEAD 2>$null)"
        if (-not $branch) {
            $branch = '（不明）'
        }
    }
    return $branch
}

## 未コミットの変更（未追跡を含む）を件数と先頭 5 件で表示する。無ければ何も出さない
function __lfscp_git_dirty_summary {
    param([string]$Repo, [string]$What)

    $lines = @(& git -C $Repo -c core.quotepath=false status --short 2>$null | Where-Object { $_ -ne '' })
    if ($lines.Count -eq 0) {
        return
    }
    Write-Host "  未コミットの変更：$($lines.Count) 件（${What}には含まれない）"
    $shown = 0
    foreach ($line in $lines) {
        if ($shown -ge 5) {
            Write-Host '    ...'
            break
        }
        Write-Host "    $line"
        $shown++
    }
}

## コマンドを実行し、標準エラーは失敗したとき（終了コードが 0 以外）だけ字下げして見せる
##   usage: __lfscp_run_quiet <実行ファイル> <引数>...   成功なら $true
##   標準出力は捨てる（バイナリは -o / -f でファイルに書かせるので、ここを通らない）
function __lfscp_run_quiet {
    $exe = $args[0]
    $rest = @($args | Select-Object -Skip 1)
    $err = Join-Path $env:LFSCP_SESSION 'meta\err'
    & $exe @rest 2>$err | Out-Null
    $rc = $LASTEXITCODE
    if ($rc -ne 0 -and (Test-Path -LiteralPath $err)) {
        foreach ($line in [System.IO.File]::ReadAllLines($err)) {
            __lfscp_err "    $line"
        }
    }
    Remove-Item -LiteralPath $err -Force -ErrorAction SilentlyContinue
    return ($rc -eq 0)
}

######################################################################
## ディスク上の現物を包む形式（tar-gz / tar-bz2 / tar-xz / zip）の共通部分
######################################################################

## 元＝パスそのもの（ファイルでもフォルダでも）。絶対パスにして返す。だめなら理由を投げる
function __lfscp_path_resolve {
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        throw '存在しない'
    }
    $p = __lfscp_abs_path $Path
    if ($p -eq [System.IO.Path]::GetPathRoot($p)) {
        throw "$p は対象にできない"
    }
    return $p
}

## tar で包む。usage: __lfscp_tar_create '-z'|'-j'|'-J' <元> <作業ファイル>
##   PowerShell の関数に渡す - で始まる値は引用する（裸の -z はパラメーター名、-- は束縛の終わりとして食われる）
function __lfscp_tar_create {
    param([string]$Flag, [string]$Src, [string]$Work)
    return (__lfscp_run_quiet (__lfscp_tar) '-c' $Flag '-f' $Work '-C' ([System.IO.Path]::GetDirectoryName($Src)) '--' ([System.IO.Path]::GetFileName($Src)))
}

## tar.exe で読み通せること（圧縮の壊れも、zip の壊れもここで分かる）
function __lfscp_tar_verify {
    param([string]$Work)
    return (__lfscp_run_quiet (__lfscp_tar) '-tf' $Work)
}

## 先頭の . を外す（.rayrc → rayrc）
function __lfscp_strip_dots {
    param([string]$Name)
    return ($Name -replace '^\.+', '')
}

######################################################################
## manifest.tsv：名前<TAB>形式<TAB>元の絶対パス（UTF-8、BOM なし、LF）
##   名前の衝突と置き換えの判断にだけ使う（一覧は out\ の実物から作る）
##   名前と元の比べ方は NTFS と同じく大文字小文字を区別しない（PowerShell の -eq）
######################################################################

function __lfscp_manifest_path {
    return (Join-Path $env:LFSCP_SESSION 'meta\manifest.tsv')
}

function __lfscp_manifest_rows {
    $manifest = __lfscp_manifest_path
    if (-not (Test-Path -LiteralPath $manifest)) {
        return
    }
    foreach ($line in [System.IO.File]::ReadAllLines($manifest, $script:__lfscp_utf8)) {
        if ($line -eq '') {
            continue
        }
        $cols = $line -split "`t", 3
        [pscustomobject]@{ Name = $cols[0]; Format = $cols[1]; Src = $cols[2] }
    }
}

## 同じ（形式, 元）で前に作った名前を返す。無ければ $null
function __lfscp_manifest_lookup {
    param([string]$Format, [string]$Src)

    $found = $null
    foreach ($row in @(__lfscp_manifest_rows)) {
        if ($row.Format -eq $Format -and $row.Src -eq $Src) {
            $found = $row.Name
        }
    }
    return $found
}

## 名前<TAB>形式<TAB>元 を記録する。同じ（形式, 元）と同じ名前の古い行は消す
##   （かごで消した名前を別の元が使ったとき、古い行が新しいファイルを指さないように）
function __lfscp_manifest_put {
    param([string]$Name, [string]$Format, [string]$Src)

    $sb = [System.Text.StringBuilder]::new()
    foreach ($row in @(__lfscp_manifest_rows)) {
        if ($row.Name -eq $Name -or ($row.Format -eq $Format -and $row.Src -eq $Src)) {
            continue
        }
        [void]$sb.Append("$($row.Name)`t$($row.Format)`t$($row.Src)`n")
    }
    [void]$sb.Append("$Name`t$Format`t$Src`n")
    $manifest = __lfscp_manifest_path
    $tmp = "$manifest.tmp"
    [System.IO.File]::WriteAllText($tmp, $sb.ToString(), $script:__lfscp_utf8)
    Move-Item -LiteralPath $tmp -Destination $manifest -Force
}

## out\ の中で空いている名前を返す
##   usage: __lfscp_pick_name <stem> <ext> <親フォルダ名> <空いているとみなす名前（置き換え対象）>
##   <stem><ext> → <親>_<stem><ext> → <親>_<stem>_2<ext> → ...
function __lfscp_pick_name {
    param([string]$Stem, [string]$Ext, [string]$Parent, [string]$Reserved)

    $out = Join-Path $env:LFSCP_SESSION 'out'
    $free = {
        param([string]$n)
        ($Reserved -and $n -eq $Reserved) -or -not (Test-Path -LiteralPath (Join-Path $out $n))
    }

    $name = "$Stem$Ext"
    if (-not (& $free $name)) {
        $name = "${Parent}_$Stem$Ext"
        $i = 2
        while (-not (& $free $name)) {
            $name = "${Parent}_${Stem}_$i$Ext"
            $i++
        }
    }
    return $name
}
