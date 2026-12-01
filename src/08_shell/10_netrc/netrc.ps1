## bash / zsh の netrc.sh / netrc.zsh と同じ規則で、~/.ssh 以下の *.netrc をつなぐ。
## 違いは書き先だけ: Windows では symlink に権限が要るので、%USERPROFILE%\_netrc そのものを書き直す。

## __rayrc_netrc_merge: つないだ中身を返す（改行は LF）。fd が無ければ警告して $null を返す（呼び出し元は今の _netrc を残す）
##   1. fd で深さに制限なく探し、一時フォルダ（data dir の tmp.<pid>）へ、名前を変えてコピーする:
##        10_git.netrc → 10_git.netrc、nissan\10_git.netrc → 10_git@nissan.netrc（フォルダの区切りは _ に）
##      つなぐ順番はこの名前の ordinal 順。先頭に番号を付ければ、フォルダをまたいで順番を決められる
##   2. fd の既定どおり、ドットで始まるファイルとフォルダは探さず、symlink の先も辿らない。--no-ignore で .gitignore を見ない
##   3. 行頭（前に空白があってもよい）が # の行は消す。各ファイルの先頭と末尾の空行は落とし、ファイルの間には空行を 1 行置く。
##      ファイルの中の空行はそのまま残す（macdef の終わりの印）
## fd は 06_filesearch/10_fd が Scoop で入れる。
function __rayrc_netrc_merge {
    $fd = @(Get-Command fd -CommandType Application -ErrorAction SilentlyContinue)[0]
    if (-not $fd) {
        Write-Warning "[rayrc] fd not found; $(Join-Path $HOME '_netrc') is left as it is"
        return $null
    }

    $ssh = Join-Path $HOME '.ssh'
    $tmp = Join-Path $__rayrc_data_dir "tmp.$PID"
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Path $tmp -Force | Out-Null
    try {
        if (Test-Path -LiteralPath $ssh -PathType Container) {
            foreach ($rel in @(& $fd.Source --base-directory $ssh --no-ignore --case-sensitive --type f --glob '*.netrc')) {
                $rel   = $rel -replace '^\.[\\/]', ''
                $parts = @($rel -split '[\\/]')
                $name  = $parts[-1].Substring(0, $parts[-1].Length - '.netrc'.Length)
                if ($parts.Count -gt 1) { $name += '@' + ($parts[0..($parts.Count - 2)] -join '_') }
                $name += '.netrc'
                $dest = Join-Path $tmp $name
                if (Test-Path -LiteralPath $dest) {
                    Write-Warning "[rayrc] ~/.ssh/$rel is skipped: $name is already taken by another file"
                    continue
                }
                try { Copy-Item -LiteralPath (Join-Path $ssh $rel) -Destination $dest -ErrorAction Stop }
                catch { Write-Warning "[rayrc] failed to copy ~/.ssh/${rel}; skipped" }
            }
        }

        [string[]]$names = @(Get-ChildItem -LiteralPath $tmp -File | ForEach-Object { $_.Name })
        [Array]::Sort($names, [StringComparer]::Ordinal)

        $merged = New-Object System.Text.StringBuilder
        foreach ($n in $names) {
            $chunk  = New-Object System.Text.StringBuilder
            $blanks = 0
            foreach ($line in [IO.File]::ReadAllLines((Join-Path $tmp $n))) {
                $trimmed = $line.TrimStart()
                if ($trimmed.StartsWith('#')) { continue }
                if ($trimmed.Length -eq 0) {
                    if ($chunk.Length -gt 0) { $blanks++ }
                    continue
                }
                [void]$chunk.Append("`n" * $blanks).Append($line).Append("`n")
                $blanks = 0
            }
            if ($chunk.Length -eq 0) { continue }
            if ($merged.Length -gt 0) { [void]$merged.Append("`n") }
            [void]$merged.Append($chunk.ToString())
        }
        $merged.ToString()
    }
    finally {
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

## __rayrc_netrc_write <Path> <Content>
##   中身が変わったときだけ、一時ファイルに書いて置き換える（UTF-8、BOM なし）。
##   同時に起動したセッションが、書きかけのファイルを読まないようにするため
function __rayrc_netrc_write {
    param([Parameter(Mandatory = $true)][string]$Path, [AllowEmptyString()][string]$Content)
    if ((Test-Path -LiteralPath $Path -PathType Leaf) -and [IO.File]::ReadAllText($Path) -ceq $Content) { return }
    $tmp = "$Path.rayrc_tmp_$PID"
    try {
        [IO.File]::WriteAllText($tmp, $Content, (New-Object System.Text.UTF8Encoding $false))
        Move-Item -LiteralPath $tmp -Destination $Path -Force -ErrorAction Stop
    }
    catch {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        Write-Warning "[rayrc] failed to write ${Path}: $_"
    }
}
