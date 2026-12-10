######################################################################
#
# Installer（main.ps1 / install.ps1 のどちらからでも使える。読み込みの最後に __rayrc_* ごと消える）
#
######################################################################

## __rayrc_retry { <成否を $true / $false で返す処理> }
##   失敗したら 1 / 2 / 3 秒あけて、最大 3 回やり直す（計 4 回）。最後の成否を返す。
##   ダウンロードの SSL / 接続断が、同じコマンドを数回打ち直すと通る環境があるため。
##   処理は呼び出し元の変数をそのまま読める（scriptblock の動的スコープ）。この関数の変数名と被らせないこと
function __rayrc_retry {
    param([Parameter(Mandatory = $true)][scriptblock]$__rayrc_action)
    foreach ($__rayrc_delay in 0, 1, 2, 3) {
        if ($__rayrc_delay -gt 0) { Start-Sleep -Seconds $__rayrc_delay }
        if (@(& $__rayrc_action)[-1] -eq $true) { return $true }
    }
    $false
}

## __rayrc_scoop_install <app> [-Bucket <name>]
##   取得は Scoop に任せる（D2）。Scoop は、既に入っているアプリには警告を出すだけで何もしない（exit 0）。
##   Scoop の出力は捨て（表示は facade の "setting up for" の行だけ）、失敗は __rayrc_retry でやり直す。
##   Scoop は失敗時に exit 1 する（abort）ので、$LASTEXITCODE で成否を見る
function __rayrc_scoop_install {
    param([Parameter(Mandatory = $true)][string]$App, [string]$Bucket)
    if (-not (Get-Command scoop -ErrorAction SilentlyContinue)) {
        Write-Warning "[rayrc] scoop not found; skipped $App"
        return
    }
    if ($Bucket -and -not (@(scoop bucket list) | Where-Object { $_.Name -eq $Bucket })) {
        if (-not (__rayrc_retry { scoop bucket add $Bucket *> $null; $LASTEXITCODE -eq 0 })) {
            Write-Warning "[rayrc] failed to add scoop bucket $Bucket; skipped $App"
            return
        }
    }
    if (-not (__rayrc_retry { scoop install $App *> $null; $LASTEXITCODE -eq 0 })) {
        Write-Warning "[rayrc] failed to install $App (scoop install $App)"
    }
}

## __rayrc_run_installer <Url> [-Environment @{ NAME = 'value' }]
##   公式の PowerShell installer（irm <url> | iex で使う前提のもの）を子プロセスで実行し、成否を返す。
##   installer の exit / Set-StrictMode / 変数がこのセッションに漏れない（claude の installer は失敗時に exit する）。
##   子プロセスの中でも do { } while ($false) で囲む: Scoop の installer は iex から呼ばれると、失敗時に
##   $LASTEXITCODE を立ててから break するだけなので、ループで break を受け止めて exit $LASTEXITCODE で返す。
##   投げられた例外は 1 にする。-Environment はその子プロセスにだけ渡す。出力は bash の `>&/dev/null` と同じく捨てる。
##   失敗は __rayrc_retry でやり直す（Scoop と同じく、ダウンロードの一時的な失敗を吸収する）
function __rayrc_run_installer {
    param([Parameter(Mandatory = $true)][string]$Url, [hashtable]$Environment = @{})
    $saved = @{}
    foreach ($name in $Environment.Keys) {
        $saved[$name] = [Environment]::GetEnvironmentVariable($name)
        [Environment]::SetEnvironmentVariable($name, [string]$Environment[$name])
    }
    try {
        $command = "try { do { Invoke-RestMethod -Uri '$Url' | Invoke-Expression } while (`$false) } catch { exit 1 }; exit `$LASTEXITCODE"
        $pwshPath = (Get-Process -Id $PID).Path
        __rayrc_retry {
            & $pwshPath -NoProfile -ExecutionPolicy Bypass -Command $command *> $null
            $LASTEXITCODE -eq 0
        }
    }
    finally {
        foreach ($name in $saved.Keys) {
            [Environment]::SetEnvironmentVariable($name, $saved[$name])
        }
    }
}

## __rayrc_link_dir <Link> <Target>
##   <Link> を <Target> への junction にする（Windows 以外の pwsh では symlink。テスト用）。
##   既に <Target> を指していれば何もしない。rayrc 以外のものがあれば __rayrc_backup_item で退避する。
##   bash の 43_claude / 20_vim と同じ ad-hoc な退避。uninstall ストーリーで共通の退避 helper に置き換える
function __rayrc_link_dir {
    param([Parameter(Mandatory = $true)][string]$Link, [Parameter(Mandatory = $true)][string]$Target)
    New-Item -ItemType Directory -Force -Path $Target | Out-Null
    $item = Get-Item -LiteralPath $Link -Force -ErrorAction SilentlyContinue
    if ($item) {
        if ($item.LinkType -and @($item.Target)[0] -eq $Target) { return }
        __rayrc_backup_item $Link
    }
    $type = if ($env:OS -eq 'Windows_NT') { 'Junction' } else { 'SymbolicLink' }
    New-Item -ItemType $type -Path $Link -Target $Target | Out-Null
}

## __rayrc_backup_dir
##   このモジュールの退避先 ~/.local/rayrc/backup/<data path>/（例: shell/netrc）を作り、そのパスを返す。
##   bash / zsh の __rayrc_backup_dir（core/installer.{sh,zsh}）と同じ場所。新しい退避はここへ寄せる
function __rayrc_backup_dir {
    $dir = Join-Path $HOME '.local'
    $dir = Join-Path $dir 'rayrc'
    $dir = Join-Path $dir 'backup'
    $dir = Join-Path $dir $__rayrc_data_dir.Substring($__rayrc_libs_dir.Length).TrimStart('\', '/')
    New-Item -ItemType Directory -Force -Path $dir -ErrorAction Stop | Out-Null
    $dir
}

## __rayrc_backup_item <Path>: <Path>_rayrc_bkup_<timestamp> へ移す（無ければ何もしない）
function __rayrc_backup_item {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue)) { return }
    $dest = "${Path}_rayrc_bkup_$(Get-Date -Format yyyyMMdd_HHmmss)"
    Move-Item -LiteralPath $Path -Destination $dest
    Write-Host "[rayrc] backed up $Path -> $dest"
}
