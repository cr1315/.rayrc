######################################################################
## lfscp: lf の中で選んで作ったもの（かご = セッションの out/）を、元の側から先へ運ぶ
##
##   lfscp [-Source] <元> [-Destination] <先> [-RayrcDir <string>] [-KeepSession]
##   別名 scp-lf（PowerShell の動詞-名詞の流儀）
##
##   元と先は scp の書き方で、ちょうど片方に host: を付ける（左が元、右が先）
##   lfscp ec2-dev: .                    # 下り：リモートの ~ から lf、カレントへ
##   lfscp ec2-dev:~/work C:\tmp\in      # 下り：~/work から lf、C:\tmp\in へ（無ければ作る）
##   lfscp ec2:~/work .\out              # 下り：ec2 は部分一致なので fzf で選ぶ
##   lfscp :~/work .                     # 下り：ホストを fzf で選ぶ
##
##   - 元はフォルダでもファイルでもよく、lf の開始位置になる（ファイルなら親で開き、カーソルを置く）
##   - 先は常にフォルダとして扱い、無ければ作ってその中に入れる
##     （scp の「存在しない先はその名前に改名してコピー」とは、意図して違う）
##   - 1 文字＋コロン（C: など）はドライブ。1 文字のホスト名は使えない（scp.exe と同じ扱い）
##
## 下りの流れ（接続は 3 回。Windows の OpenSSH は ControlMaster が使えない）
##   1. ssh.exe -t <host> '<rayrc>/src/10_viewer/48_lfscp/lfscp -o /tmp/lfscp-<user>-<ID> -s <元のパス>'
##      リモートで lf が開き、t 系のキーで作ったものがセッションの out/ に入る
##   2. scp.exe -r <host>:<セッション>/out <先>/.lfscp-<ID>（失敗したら計 3 回まで）→ 先へ移す
##   3. ssh.exe <host> 'rm -rf -- <セッション>'（取得に失敗したときだけ残す）
##   形式の知識は元の側の lfscp に閉じる。ここはパスの決定・運搬・片付けだけ
##
## 注意
##   - ssh は関数で上書きしているので、中では必ず ssh.exe / scp.exe を使う
##   - lf の画面が壊れるので、1 の出力は変数で受けない
##   - PowerShell 5.1 は外部コマンドへの引数の中の " を消すので、リモートに渡す文字列に
##     " を入れない（リモートのパス / -RayrcDir の検査とセッション名の置き換えでそれを保証する）
##   - リモートはリンク（libs/bin/lfscp）ではなく src の実体をフルパスで呼ぶ。
##     非対話の ssh では PATH が効かず、install 前の git pull 直後でも動かすため
######################################################################

## scp の書き方の 1 つを、手元かリモート（ホストとパス）に分ける。上から順に見る
##   C:\work、D:        手元（ドライブ。1 文字＋コロンはホストにしない）
##   \\server\share     手元（UNC）
##   host:path、:path   リモート（ホストは空でもよい。user@host もそのまま）
##   それ以外           手元（.、.\out、~\Downloads）
##   IPv6 の [::1]: は扱わない
function Split-LfscpEndpoint {
    param([string]$Value)

    if ($Value -match '^[A-Za-z]:([\\/]|$)' -or $Value -match '^\\\\') {
        return [pscustomobject]@{ IsRemote = $false; HostName = $null; Path = $Value }
    }
    if ($Value -match '^([^:/\\]*):(.*)$') {
        return [pscustomobject]@{ IsRemote = $true; HostName = $Matches[1]; Path = $Matches[2] }
    }
    return [pscustomobject]@{ IsRemote = $false; HostName = $null; Path = $Value }
}

function Write-LfscpUsage {
    Write-Host @'
usage: lfscp <元> <先> [-RayrcDir <string>] [-KeepSession]
  ちょうど片方に host: を付ける（左が元、右が先）。host を空にすると（:path）fzf で選ぶ
    lfscp ec2-dev: .                 下り：リモートの ~ から lf を開き、カレントへ
    lfscp ec2-dev:~/work C:\tmp\in   下り：~/work から lf を開き、C:\tmp\in へ
  元はフォルダでもファイルでもよい（ファイルなら親で開き、カーソルを置く）
  先は常にフォルダ。無ければ作り、その中に入れる（scp の「その名前に改名してコピー」とは違う）
  1 文字＋コロン（C: など）はドライブ。1 文字のホスト名は使えない
'@
}

## リモートのパスと同じ形の ID（yyyyMMdd-HHmmss-<乱数4桁>）
function New-LfscpSessionId {
    '{0}-{1:D4}' -f (Get-Date -Format 'yyyyMMdd-HHmmss'), (Get-Random -Minimum 0 -Maximum 10000)
}

## リモートのセッションのパス /tmp/lfscp-<user>-<ID>（ここで丸ごと決める。scp と rm も同じ文字列を使う）
##   <user> はただのラベル。リモートの検査を通すため [A-Za-z0-9._-] 以外は _ にする
function Get-LfscpRemoteSession {
    param(
        [Parameter(Mandatory = $true)][string]$SshHost,
        [Parameter(Mandatory = $true)][string]$Id
    )

    $user = $null
    foreach ($line in @(& ssh.exe -G $SshHost 2>$null)) {
        if ("$line" -match '^user\s+(\S+)') {
            $user = $Matches[1]
            break
        }
    }
    if (-not $user) {
        $user = $env:USERNAME
    }
    $user = $user -replace '[^A-Za-z0-9._-]', '_'
    return "/tmp/lfscp-$user-$Id"
}

## フォルダ $From を、まだ無い名前 $To へ運ぶ（scp の書き方。リモートは host:path）。成功したときだけ $To が残る
##   コピー先が存在しないと scp -r はそのフォルダを作って中身を入れる（ワイルドカードを使わない）
##   rsync などに差し替えるときは、この関数の中だけを変える
##   値を返さないのは、式の中で呼ぶと scp.exe の標準出力が取り込まれ、進み具合が端末に出なくなるため
##   （文として呼べば、scp.exe はそのまま端末に書く）
function Invoke-LfscpCopy {
    param(
        [Parameter(Mandatory = $true)][string]$From,
        [Parameter(Mandatory = $true)][string]$To,
        [int]$Attempts = 3,
        [int]$WaitSeconds = 3
    )

    for ($i = 1; $i -le $Attempts; $i++) {
        if (Test-Path -LiteralPath $To) {
            Remove-Item -LiteralPath $To -Recurse -Force
        }
        Write-Host "& scp.exe -r '$From' '$To'"
        & scp.exe -r $From $To
        $code = $LASTEXITCODE
        if ($code -eq 0 -and (Test-Path -LiteralPath $To -PathType Container)) {
            return
        }
        Write-Warning "scp.exe に失敗しました（終了コード $code、$i / $Attempts 回目）"
        if ($i -lt $Attempts) {
            Start-Sleep -Seconds $WaitSeconds
        }
    }

    if (Test-Path -LiteralPath $To) {
        Remove-Item -LiteralPath $To -Recurse -Force
    }
}

## 下り：リモートの lf でかごを作り、手元の先へ運ぶ（引数は lfscp が検査済み）
function Invoke-LfscpDownload {
    param(
        [Parameter(Mandatory = $true)][string]$SshHost,
        [Parameter(Mandatory = $true)][string]$StartPath,
        [Parameter(Mandatory = $true)][string]$Destination,
        [Parameter(Mandatory = $true)][string]$RayrcDir,
        [switch]$KeepSession
    )

    ## 1. セッションのパス
    $id = New-LfscpSessionId
    $session = Get-LfscpRemoteSession -SshHost $SshHost -Id $id
    $remoteScript = "$RayrcDir/src/10_viewer/48_lfscp/lfscp"
    ## ~ はリモートのシェルに展開させる
    $remoteCmd = "$remoteScript -o $session -s $StartPath"

    $keep = [bool]$KeepSession
    $destFull = $null
    $fetched = @()
    try {
        ## 2. 対話の接続（lf の中で作る）。出力は受けない
        Write-Host "& ssh.exe -t $SshHost '$remoteCmd'"
        & ssh.exe -t $SshHost $remoteCmd
        $code = $LASTEXITCODE

        switch ($code) {
            0 { }
            2 {
                Write-Host 'かごが空なので、何もしません'
                return
            }
            { $_ -eq 126 -or $_ -eq 127 } {
                Write-Error "リモートに $remoteScript が無いか、実行できません（終了コード $code）。リモートの rayrc を最新にしてください（git pull）"
                return
            }
            255 {
                Write-Error "$SshHost に接続できませんでした（ssh.exe の終了コード 255）"
                return
            }
            default {
                Write-Error "リモートでエラーが起きました（終了コード $code）"
                return
            }
        }

        ## 3. 先を作る（運ぶものがあると決まってから。空振りで空のフォルダを残さない）
        try {
            $null = New-Item -ItemType Directory -Force -Path $Destination -ErrorAction Stop
            $destFull = (Resolve-Path -LiteralPath $Destination -ErrorAction Stop).ProviderPath
        }
        catch {
            $keep = $true
            Write-Error "先のフォルダを作れません：$Destination（$($_.Exception.Message)）。リモートのセッションを残しています（24 時間後に自動で消えます）"
            Write-Host '取るとき（コピー先はまだ無いフォルダにする）：'
            Write-Host "  & scp.exe -r '${SshHost}:$session/out' '<まだ無いフォルダ>'"
            Write-Host "取り終えたら：& ssh.exe $SshHost 'rm -rf -- $session'"
            return
        }
        $staging = Join-Path $destFull ".lfscp-$id"

        ## 4. 取得。失敗し続けたらリモートを残し、取り直しのコマンドを出す
        Invoke-LfscpCopy -From "${SshHost}:$session/out" -To $staging
        if (-not (Test-Path -LiteralPath $staging -PathType Container)) {
            $keep = $true
            Write-Error "取得に失敗しました。リモートのセッションを残しています（24 時間後に自動で消えます）"
            Write-Host '取り直すとき（コピー先はまだ無いフォルダにする）：'
            Write-Host "  & scp.exe -r '${SshHost}:$session/out' '$staging'"
            Write-Host "取り終えたら：& ssh.exe $SshHost 'rm -rf -- $session'"
            return
        }

        ## 5. ステージングから先へ 1 件ずつ移す（同名は上書きして印を付ける）
        foreach ($item in @(Get-ChildItem -LiteralPath $staging -Force | Sort-Object Name)) {
            $target = Join-Path $destFull $item.Name
            $overwrote = Test-Path -LiteralPath $target
            Move-Item -LiteralPath $item.FullName -Destination $target -Force
            $fetched += [pscustomobject]@{ Item = (Get-Item -LiteralPath $target -Force); Overwrote = $overwrote }
        }
        Remove-Item -LiteralPath $staging -Recurse -Force
    }
    finally {
        ## 6. 後片付け（中止・失敗・Ctrl-C でも。取得に失敗したときと -KeepSession のときは残す）
        if ($keep) {
            if ($KeepSession) {
                Write-Host "リモートのセッションは残しています（24 時間後に自動で消えます）：${SshHost}:$session"
            }
        }
        else {
            & ssh.exe $SshHost "rm -rf -- $session"
            if ($LASTEXITCODE -ne 0) {
                Write-Warning "リモートの後片付けに失敗しました：${SshHost}:$session"
            }
        }
    }

    ## 7. 一覧（.bundle だけ refs の数を出す。ほかはリモートで検証済みなので手元では見直さない）
    if ($fetched.Count -eq 0) {
        return
    }
    $hasGit = [bool](Get-Command -CommandType Application git -ErrorAction SilentlyContinue)
    Write-Host ''
    Write-Host "== 取得したもの（$($fetched.Count) 件）：$destFull"
    foreach ($entry in $fetched) {
        $f = $entry.Item
        $len = if ($f -is [System.IO.FileInfo]) { $f.Length } else { 0 }
        $size = if ($len -ge 1MB) { '{0:N1}MB' -f ($len / 1MB) }
        elseif ($len -ge 1KB) { '{0:N1}KB' -f ($len / 1KB) }
        else { "${len}B" }

        $notes = @()
        if ($entry.Overwrote) {
            $notes += '上書き'
        }
        if ($hasGit -and $f.Name -like '*.bundle') {
            ## verify は手元のリポジトリが要るので、list-heads で読めることだけ確かめる
            $heads = @(& git bundle list-heads $f.FullName 2>$null)
            if ($LASTEXITCODE -eq 0) {
                $notes += "refs $($heads.Count)"
            }
            else {
                $notes += '読めません（git bundle list-heads に失敗）'
            }
        }
        Write-Host ('  {0}  {1}  {2}' -f $f.Name, $size, ($notes -join '、'))
    }
}

function lfscp {
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)]
        [string]$Source,
        [Parameter(Position = 1)]
        [string]$Destination,
        [string]$RayrcDir = '~/.rayrc',
        [Alias('KeepRemote')]
        [switch]$KeepSession,
        ## 3 つ目以降の位置引数を受け、PowerShell の束縛エラーではなく usage で止める
        [Parameter(ValueFromRemainingArguments = $true)]
        [string[]]$Rest
    )

    ## 1. 引数の数（Mandatory は付けない。PowerShell の対話プロンプトを出さない）
    $extra = $null -ne $Rest -and $Rest.Count -gt 0
    if ($extra -or [string]::IsNullOrEmpty($Source) -or [string]::IsNullOrEmpty($Destination)) {
        Write-Error '元と先の 2 つを指定してください'
        if (-not $extra -and $Source -and -not $Destination) {
            ## v1 の lfscp <host> [開始フォルダ] [保存先] から移ってきた人への案内
            if ((Split-LfscpEndpoint $Source).IsRemote) {
                Write-Host "例：lfscp $Source ."
            }
            elseif (-not (Test-Path -LiteralPath $Source)) {
                Write-Host "v1 の lfscp $Source は、lfscp ${Source}: . になりました"
            }
        }
        Write-LfscpUsage
        return
    }

    ## 2. 向き（ちょうど片方がリモート）
    $src = Split-LfscpEndpoint $Source
    $dst = Split-LfscpEndpoint $Destination
    if ($src.IsRemote -eq $dst.IsRemote) {
        if ($src.IsRemote) {
            Write-Error "リモート同士は扱いません：$Source → $Destination"
        }
        else {
            Write-Error "手元同士は扱いません（どちらか片方に host: を付けます）：$Source → $Destination"
        }
        Write-LfscpUsage
        return
    }
    $remote = if ($src.IsRemote) { $src } else { $dst }
    $remotePath = if ($remote.Path) { $remote.Path } else { '~' }

    ## 3. リモートに渡す文字列に、引用符や空白を入れない（~ はリモートのシェルに展開させる）
    $safePattern = '^[A-Za-z0-9~/._-]+$'
    if ($remotePath -notmatch $safePattern) {
        Write-Error "リモートのパスに使えるのは英数字と ~ / . - _ だけです：$remotePath"
        return
    }
    if ($RayrcDir -notmatch $safePattern) {
        Write-Error "-RayrcDir に使えるのは英数字と ~ / . - _ だけです：$RayrcDir"
        return
    }

    if ($dst.IsRemote) {
        Write-Error '上り（手元 → リモート）はまだありません'
        return
    }

    ## 4. 手元の先（作るのは運ぶものがあると決まってから。ここでは同じ名前のファイルが無いことだけ見る）
    if (Test-Path -LiteralPath $Destination -PathType Leaf) {
        Write-Error "先に同じ名前のファイルがあります（先はフォルダとして扱います）：$Destination"
        return
    }

    ## 5. ホストを決める（10_fzf の Get-RayrcSshHost。完全一致はそのまま、部分一致や空は fzf、
    ##    どれにも当たらなければ値をそのまま使う。関数が無ければ値をそのままホスト名に使う）
    $hasPicker = [bool](Get-Command Get-RayrcSshHost -ErrorAction SilentlyContinue)
    $sshHost = if ($hasPicker) { Get-RayrcSshHost $remote.HostName } else { $remote.HostName }
    if (-not $sshHost) {
        if (-not $hasPicker) {
            Write-Error '接続先を指定してください（host:path の host）'
        }
        return
    }

    Invoke-LfscpDownload -SshHost $sshHost -StartPath $remotePath -Destination $Destination -RayrcDir $RayrcDir -KeepSession:$KeepSession
}

Set-Alias scp-lf lfscp
