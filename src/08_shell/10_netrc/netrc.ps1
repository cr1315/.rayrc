## bash / zsh の netrc.sh / netrc.zsh と同じ規則で、~/.ssh/*.netrc をつなぐ。
## 違いは書き先だけ: Windows では symlink に権限が要るので、%USERPROFILE%\_netrc そのものを書き直す。

## __rayrc_netrc_sources: ~/.ssh/*.netrc を名前の ordinal 順に返す（bash の glob と同じく、ドットで始まる名前と大文字小文字違いは含めない）
function __rayrc_netrc_sources {
    $dir = Join-Path $HOME '.ssh'
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { return }
    [string[]]$names = @(Get-ChildItem -LiteralPath $dir -File -Force -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -clike '*.netrc' -and -not $_.Name.StartsWith('.') } |
        ForEach-Object { $_.Name })
    [Array]::Sort($names, [StringComparer]::Ordinal)
    foreach ($name in $names) { Join-Path $dir $name }
}

## __rayrc_netrc_merge: つないだ中身を返す（改行は LF）
##   - 行頭（前に空白があってもよい）が # の行は消す
##   - 各ファイルの先頭と末尾の空行は落とし、ファイルの間には空行を 1 行置く。ファイルの中の空行はそのまま残す（macdef の終わりの印）
##   - 読めないファイルは飛ばす
function __rayrc_netrc_merge {
    $merged = New-Object System.Text.StringBuilder
    foreach ($file in @(__rayrc_netrc_sources)) {
        try { $lines = [IO.File]::ReadAllLines($file) } catch { continue }
        $chunk  = New-Object System.Text.StringBuilder
        $blanks = 0
        foreach ($line in $lines) {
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
