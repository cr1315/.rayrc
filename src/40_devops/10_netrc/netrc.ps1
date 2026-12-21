## bash / zsh の netrc.sh / netrc.zsh と同じ規則で、~/.ssh 以下の *.netrc をつなぐ。
## 違いは書き先だけ: Windows では symlink に権限が要るので、%USERPROFILE%\_netrc そのものを書き直す。

## __rayrc_netrc_merge: つないだ中身を返す。fd が無ければ警告して $null を返す（呼び出し元は今の _netrc を残す）
##   1. fd で深さに制限なく探し、一時フォルダ（data dir の tmp.<pid>）へ、名前を変えてコピーする:
##        10_git.netrc → 10_git.netrc、nissan\10_git.netrc → 10_git@nissan.netrc（フォルダの区切りは _ に）
##      つなぐ順番はこの名前の ordinal 順。先頭に番号を付ければ、フォルダをまたいで順番を決められる
##   2. fd の既定どおり、ドットで始まるファイルとフォルダは探さず、symlink の先も辿らない。--no-ignore で .gitignore を見ない
##   3. 中身は手を加えずにつなぐ（コメントも残す）。各ファイルの前に元のパスの見出しを置き（区切りは /）、
##      ファイルの間は空行を 2 行あける。末尾に改行が無いファイルにだけ、改行を足す。
##      パスの行が `# ` で始まるのは Python の netrc のため（netrc.sh を参照）
## fd は filesearch/fd が Scoop で入れる。起動のたびに走るので、shim を通さずに実体を起動する（__rayrc_resolve_exe）
function __rayrc_netrc_merge {
    $fd = __rayrc_resolve_exe fd
    if (-not $fd) {
        Write-Warning "[rayrc] fd not found; $(Join-Path $HOME '_netrc') is left as it is"
        return $null
    }

    $ssh = Join-Path $HOME '.ssh'
    $tmp = Join-Path $__rayrc_data_dir "tmp.$PID"
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Path $tmp -Force | Out-Null
    ## $origin[<一時フォルダでの名前>] = ~/.ssh からの相対パス（見出しに使う）
    $origin = @{}
    try {
        if (Test-Path -LiteralPath $ssh -PathType Container) {
            foreach ($rel in @(& $fd --base-directory $ssh --no-ignore --case-sensitive --type f --glob '*.netrc')) {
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
                try {
                    Copy-Item -LiteralPath (Join-Path $ssh $rel) -Destination $dest -ErrorAction Stop
                    $origin[$name] = $parts -join '/'
                }
                catch { Write-Warning "[rayrc] failed to copy ~/.ssh/${rel}; skipped" }
            }
        }

        [string[]]$names = @(Get-ChildItem -LiteralPath $tmp -File | ForEach-Object { $_.Name })
        [Array]::Sort($names, [StringComparer]::Ordinal)

        $bar    = '#######################################################################'
        $merged = New-Object System.Text.StringBuilder
        $sep    = ''
        foreach ($n in $names) {
            $content = [IO.File]::ReadAllText((Join-Path $tmp $n))
            if ($content.Length -gt 0 -and -not $content.EndsWith("`n")) { $content += "`n" }
            [void]$merged.Append("$sep$bar`n##`n# ~/.ssh/$($origin[$n])`n##`n$bar`n").Append($content)
            $sep = "`n`n"
        }
        $merged.ToString()
    }
    finally {
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

## __rayrc_netrc_pull: netrc.sh の __rayrc_netrc_pull と同じ規則で、~/.ssh を upstream へ fast-forward だけで追いつかせる。
##   成功と、何もしないとき（git が無い / ~/.ssh が repo の top でない / upstream が無い）は $true。失敗は警告して $false。
##   bash / zsh との違い:
##     - umask は無い（新しいファイルは ~/.ssh の ACL を継ぐ）
##     - Git Credential Manager が画面を出さないよう、GCM_INTERACTIVE=never も渡す
##     - 環境変数はプロセス全体のものなので、終わったら元に戻す（install.ps1 は、ユーザーのセッションの中で呼ぶ）
##     - git の出力は捨て、失敗したときの最後の 1 行だけを警告に入れる（install の出力の規約）
function __rayrc_netrc_pull {
    $git = __rayrc_resolve_exe git
    if (-not $git) { return $true }

    $ssh = Join-Path $HOME '.ssh'
    $top = & $git -C $ssh rev-parse --show-toplevel 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $top) { return $true }
    if ([IO.Path]::GetFullPath($top).TrimEnd('\', '/') -ne [IO.Path]::GetFullPath($ssh).TrimEnd('\', '/')) { return $true }
    & $git -C $ssh rev-parse --symbolic-full-name '@{u}' *> $null
    if ($LASTEXITCODE -ne 0) { return $true }

    $sshCmd = $env:GIT_SSH_COMMAND
    if (-not $sshCmd) { $sshCmd = & $git -C $ssh config --get core.sshCommand }
    if ($sshCmd -or -not $env:GIT_SSH) {
        if (-not $sshCmd) { $sshCmd = 'ssh' }
        $sshCmd += ' -o BatchMode=yes -o ConnectTimeout=10'
    }

    $names = 'GIT_TERMINAL_PROMPT', 'GCM_INTERACTIVE', 'GIT_SSH_COMMAND'
    $saved = @{}
    foreach ($n in $names) { $saved[$n] = [Environment]::GetEnvironmentVariable($n) }
    try {
        $env:GIT_TERMINAL_PROMPT = '0'
        $env:GCM_INTERACTIVE = 'never'
        if ($sshCmd) { $env:GIT_SSH_COMMAND = $sshCmd }
        $out = & $git -C $ssh fetch --quiet 2>&1
        if ($LASTEXITCODE -eq 0) { $out = & $git -C $ssh merge --ff-only --quiet '@{u}' 2>&1 }
        $ok = $LASTEXITCODE -eq 0
    }
    finally {
        foreach ($n in $names) { [Environment]::SetEnvironmentVariable($n, $saved[$n]) }
    }

    if (-not $ok) {
        Write-Warning "[rayrc] failed to fast-forward ~/.ssh to its upstream ($(@($out)[-1])); $(Join-Path $HOME '_netrc') is built from ~/.ssh as it is"
    }
    $ok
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
