######################################################################
#
# src/10_viewer/48_lfscp の Windows 側のテスト
#   main.ps1：引数の判定と段取り。ssh.exe / scp.exe は同じ名前の関数で偽物に差し替える
#             （PowerShell は関数をアプリケーションより先に解決する）。接続はしない
#   lfscp.ps1：pack。lf は使わず、LFSCP_SESSION を一時フォルダに向けてパスを引数で渡す
#             （lf と同じく pwsh で起こす）
#   一時フォルダの名前に空白を入れ、空白を含むパスでも動くことを全体で確かめる
#   usage: pwsh -NoProfile -File test/lfscp/lfscp.ps1
#          powershell -NoProfile -File test/lfscp/lfscp.ps1   （5.1 でも main.ps1 は動くこと）
#
######################################################################

## Stop にしない：5.1 は native コマンドの標準エラーをリダイレクトするとエラーとして扱う
$ErrorActionPreference = 'Continue'
Set-StrictMode -Version 2
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$script:root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).ProviderPath
$script:ctl = Join-Path $script:root 'src\10_viewer\48_lfscp'
$script:tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("lfscp test-{0}" -f [guid]::NewGuid().ToString('N').Substring(0, 8))
$script:pass = 0
$script:fail = 0
$script:log = ''

function Test-Check {
    param([string]$Name, [scriptblock]$Condition)
    $ok = $false
    try {
        $ok = [bool](& $Condition)
    }
    catch {
        $script:log += "`n(例外) $($_.Exception.Message)"
    }
    if ($ok) {
        Write-Host "ok   $Name"
        $script:pass++
    }
    else {
        Write-Host "FAIL $Name"
        foreach ($line in ($script:log -split "`n")) {
            Write-Host "       | $line"
        }
        $script:fail++
    }
}

New-Item -ItemType Directory -Path $script:tmp | Out-Null
try {
    . (Join-Path $script:ctl 'main.ps1')

    ## ---------- Split-LfscpEndpoint ----------
    $cases = @(
        @('C:\work', $false, $null, 'C:\work'),
        @('D:', $false, $null, 'D:'),
        @('c:/x', $false, $null, 'c:/x'),
        @('\\server\share', $false, $null, '\\server\share'),
        @('.', $false, $null, '.'),
        @('.\out', $false, $null, '.\out'),
        @('~\Downloads', $false, $null, '~\Downloads'),
        @('./a:b', $false, $null, './a:b'),
        @('ec2-dev:', $true, 'ec2-dev', ''),
        @('ec2-dev:~/w', $true, 'ec2-dev', '~/w'),
        @(':~/w', $true, '', '~/w'),
        @('u@10.0.0.5:', $true, 'u@10.0.0.5', ''),
        @('h:/abs/path', $false, $null, 'h:/abs/path'),
        @('hh:/abs/path', $true, 'hh', '/abs/path')
    )
    foreach ($c in $cases) {
        $r = Split-LfscpEndpoint $c[0]
        $script:log = "IsRemote=$($r.IsRemote) HostName=[$($r.HostName)] Path=[$($r.Path)]"
        $expect = $c
        Test-Check "Split-LfscpEndpoint：$($c[0]) → $(if ($c[1]) { "リモート [$($c[2])] [$($c[3])]" } else { '手元' })" {
            $r.IsRemote -eq $expect[1] -and "$($r.HostName)" -eq "$($expect[2])" -and $r.Path -eq $expect[3]
        }
    }

    ## ---------- lfscp：偽の ssh.exe / scp.exe / lf ----------
    ##   FakeSshT：ssh.exe -t の終了コード。FakeSshRm / FakeSshLand：rm / land の終了コード
    ##   FakeScp：下りで scp.exe がコピー先に置くファイル名（$null なら失敗）。FakeScpUp：上りの scp.exe の終了コード
    ##   FakeLfPack：lf の中で作るもの（かごに置くファイル名）。FakeLfExit：lf の終了コード
    $script:calls = @()
    $script:FakeSshT = 0
    $script:FakeSshRm = 0
    $script:FakeSshLand = 0
    $script:FakeScp = @('a.bundle')
    $script:FakeScpUp = 0
    $script:FakeLfPack = @()
    $script:FakeLfExit = 0
    $script:lfArgs = @()
    $script:lfEnv = @()
    function ssh.exe {
        $script:calls += , (@('ssh') + $args)
        if ($args[0] -eq '-G') {
            'user ec2-user'
            $global:LASTEXITCODE = 0
            return
        }
        if ($args[0] -eq '-t') {
            $global:LASTEXITCODE = $script:FakeSshT
            return
        }
        if ("$($args[1])" -match '^rm ') {
            $global:LASTEXITCODE = $script:FakeSshRm
            return
        }
        if ("$($args[1])" -match ' land ') {
            '  landed'
            $global:LASTEXITCODE = $script:FakeSshLand
            return
        }
        $global:LASTEXITCODE = 0
    }
    function scp.exe {
        $script:calls += , (@('scp') + $args)
        $to = $args[-1]
        if ($to -match '^[^:\\/]{2,}:') {
            $global:LASTEXITCODE = $script:FakeScpUp
            return
        }
        if ($null -eq $script:FakeScp) {
            $global:LASTEXITCODE = 1
            return
        }
        New-Item -ItemType Directory -Path $to | Out-Null
        foreach ($n in $script:FakeScp) {
            Set-Content -LiteralPath (Join-Path $to $n) -Value 'x'
        }
        $global:LASTEXITCODE = 0
    }
    function lf {
        $script:lfArgs = @($args)
        $script:lfEnv = @($env:LFSCP_SESSION, $env:LFSCP_SELF)
        foreach ($n in $script:FakeLfPack) {
            Set-Content -LiteralPath (Join-Path $env:LFSCP_SESSION "out\$n") -Value 'x'
        }
        $global:LASTEXITCODE = $script:FakeLfExit
    }
    function Invoke-Lfscp {
        $script:calls = @()
        $ev = $null
        $out = lfscp @args -ErrorVariable ev -ErrorAction SilentlyContinue 3>&1 6>&1
        $script:log = (@($out | ForEach-Object { "$_" }) + @($ev | ForEach-Object { "error: $_" }) + @($script:calls | ForEach-Object { "call: $($_ -join ' ')" })) -join "`n"
    }
    function Test-NoConnect { @($script:calls | Where-Object { $_[0] -ne 'ssh' -or $_[1] -ne '-G' }).Count -eq 0 }

    Push-Location -LiteralPath $script:tmp
    try {
        Invoke-Lfscp ec2-dev
        Test-Check 'lfscp：引数 1 つ（v1 の lfscp ec2-dev）→ usage、lfscp ec2-dev: . を案内、接続しない' {
            $script:log -match '2 つを指定' -and $script:log -match 'lfscp ec2-dev: \.' -and $script:log -match 'usage:' -and (Test-NoConnect)
        }
        Invoke-Lfscp
        Test-Check 'lfscp：引数なし → usage、接続しない' { $script:log -match 'usage:' -and (Test-NoConnect) }
        Invoke-Lfscp ec2-dev: . extra
        Test-Check 'lfscp：引数 3 つ → usage、接続しない' { $script:log -match '2 つを指定' -and (Test-NoConnect) }
        Invoke-Lfscp aa: bb:~/x
        Test-Check 'lfscp：両方リモート → 拒否、接続しない' { $script:log -match 'リモート同士' -and (Test-NoConnect) }
        Invoke-Lfscp . .\x
        Test-Check 'lfscp：両方手元 → 拒否、接続しない' { $script:log -match '手元同士' -and (Test-NoConnect) }
        foreach ($bad in @('hh:~/a b', 'hh:~/a"b', 'hh:~/a;b')) {
            Invoke-Lfscp $bad .
            Test-Check "lfscp：リモートのパスが安全パターンの外（$bad）→ 拒否、接続しない" { $script:log -match '英数字と' -and (Test-NoConnect) }
        }
        Set-Content -LiteralPath (Join-Path $script:tmp 'afile') -Value 'x'
        Invoke-Lfscp ec2-dev: afile
        Test-Check 'lfscp：手元の先に同じ名前のファイル → 拒否、接続しない' { $script:log -match '同じ名前のファイル' -and (Test-NoConnect) }

        ## 下り：パスの組み立て
        $script:FakeSshT = 2
        Invoke-Lfscp ec2-dev: newdir
        Test-Check '下り：パスが空 → ~ から開く、/tmp/lfscp-<user>-<ID>、かごが空なら先を作らない' {
            $t = @($script:calls | Where-Object { $_[1] -eq '-t' })
            $t.Count -eq 1 -and $t[0][2] -eq 'ec2-dev' -and $t[0][3] -match '^~/\.rayrc/src/10_viewer/48_lfscp/lfscp -o /tmp/lfscp-ec2-user-\d{8}-\d{6}-\d{4} -s ~$' -and
            -not (Test-Path -LiteralPath (Join-Path $script:tmp 'newdir')) -and $script:log -match 'かごが空'
        }
        Invoke-Lfscp ec2-dev:~/work/a.txt newdir -RayrcDir /opt/rayrc
        Test-Check '下り：-s にリモートのパス（ファイルでも）、-RayrcDir' {
            $t = @($script:calls | Where-Object { $_[1] -eq '-t' })
            $t[0][3] -match '^/opt/rayrc/src/10_viewer/48_lfscp/lfscp -o \S+ -s ~/work/a\.txt$'
        }

        ## 下り：取得
        $script:FakeSshT = 0
        $script:FakeScp = @('a.bundle', 'b.tar.gz')
        Invoke-Lfscp ec2-dev:~/w 'new dir\sub'
        $dest = Join-Path $script:tmp 'new dir\sub'
        Test-Check '下り：先が無ければ作り（入れ子・空白も）、中身が入り、ステージングと後片付け' {
            (Test-Path -LiteralPath (Join-Path $dest 'a.bundle')) -and (Test-Path -LiteralPath (Join-Path $dest 'b.tar.gz')) -and
            @(Get-ChildItem -LiteralPath $dest -Force -Filter '.lfscp-*').Count -eq 0 -and
            @($script:calls | Where-Object { $_[0] -eq 'ssh' -and $_[2] -match '^rm -rf -- /tmp/lfscp-' }).Count -eq 1 -and
            $script:log -match '取得したもの（2 件）'
        }
        $script:FakeScp = @('a.bundle')
        Invoke-Lfscp ec2-dev:~/w 'new dir\sub'
        Test-Check '下り：同じ名前は上書きして印' { $script:log -match 'a\.bundle  \S+  上書き' }

        $script:FakeScp = $null
        Invoke-Lfscp ec2-dev:~/w got -KeepRemote
        Test-Check '下り：取得に失敗 → 3 回試し、リモートを残して取り直しのコマンドを出す（-KeepRemote は別名）' {
            @($script:calls | Where-Object { $_[0] -eq 'scp' }).Count -eq 3 -and
            @($script:calls | Where-Object { $_[0] -eq 'ssh' -and "$($_[2])" -match '^rm ' }).Count -eq 0 -and
            $script:log -match '取り直すとき'
        }
        $script:FakeScp = @('a.bundle')

        foreach ($pair in @(@(255, '接続できません'), @(127, 'git pull'), @(1, 'リモートでエラー'))) {
            $script:FakeSshT = $pair[0]
            Invoke-Lfscp ec2-dev: never
            $expect = $pair
            Test-Check "下り：ssh -t の終了 $($pair[0]) → エラー、先を作らない" {
                $script:log -match $expect[1] -and -not (Test-Path -LiteralPath (Join-Path $script:tmp 'never'))
            }
        }
        $script:FakeSshT = 0

        ## 上り
        $here = (Resolve-Path -LiteralPath $script:tmp).ProviderPath
        function Get-Calls { param([string]$Kind, [string]$Pattern) @($script:calls | Where-Object { $_[0] -eq $Kind -and "$($_[-1])" -match $Pattern }) }
        function Remove-KeptSession { if ($script:lfEnv.Count -gt 0 -and $script:lfEnv[0] -and (Test-Path -LiteralPath $script:lfEnv[0])) { Remove-Item -LiteralPath $script:lfEnv[0] -Recurse -Force } }

        $script:FakeLfPack = @()
        Invoke-Lfscp . ec2-dev:~/in
        Test-Check '上り：lf に session.windows.lfrc・go・開始位置（絶対パス）を渡し、LFSCP_* は lf の間だけ設定する' {
            $sess = $script:lfEnv[0]
            $script:lfArgs.Count -eq 5 -and $script:lfArgs[0] -eq '-command' -and
            $script:lfArgs[1] -eq "source '$(Join-Path $script:ctl 'session.windows.lfrc')'" -and
            $script:lfArgs[3] -eq "map go cd '$sess\out'" -and $script:lfArgs[4] -eq $here -and
            $sess -eq (Join-Path $env:TEMP ($sess -replace '^.*\\', '')) -and $sess -match '\\lfscp-\d{8}-\d{6}-\d{4}$' -and
            $script:lfEnv[1] -eq (Join-Path $script:ctl 'lfscp.ps1') -and -not $env:LFSCP_SESSION -and -not $env:LFSCP_SELF
        }
        Test-Check '上り：かごが空 → 接続せず、手元のセッションを消す' {
            $script:log -match 'かごが空' -and (Test-NoConnect) -and -not (Test-Path -LiteralPath $script:lfEnv[0])
        }

        $script:FakeLfPack = @('a.zip', 'b.tar.gz')
        Invoke-Lfscp . ec2-dev:~/in
        Test-Check '上り：かごを scp で /tmp/lfscp-<user>-<ID>（ID は手元と同じ）へ、land で先へ、手元のセッションを消す' {
            $sess = $script:lfEnv[0]
            $id = $sess -replace '^.*\\lfscp-', ''
            $scp = @(Get-Calls scp '.')
            $land = @(Get-Calls ssh ' land ')
            $scp.Count -eq 1 -and $scp[0][2] -eq "$sess\out" -and $scp[0][3] -eq "ec2-dev:/tmp/lfscp-ec2-user-$id" -and
            $land.Count -eq 1 -and $land[0][1] -eq 'ec2-dev' -and
            $land[0][2] -eq "~/.rayrc/src/10_viewer/48_lfscp/lfscp land -i /tmp/lfscp-ec2-user-$id -d ~/in" -and
            $script:log -match '送ったもの（2 件）：ec2-dev:~/in' -and $script:log -match 'landed' -and
            -not (Test-Path -LiteralPath $sess)
        }

        Invoke-Lfscp afile ec2-dev: -RayrcDir /opt/rayrc
        Test-Check '上り：元がファイル → lf に渡す、先が空 → ~、-RayrcDir' {
            $land = @(Get-Calls ssh ' land ')
            $script:lfArgs[4] -eq (Join-Path $here 'afile') -and $land.Count -eq 1 -and $land[0][2] -match '^/opt/rayrc/src/10_viewer/48_lfscp/lfscp land -i \S+ -d ~$'
        }

        Invoke-Lfscp . ec2-dev:~/in -KeepSession
        Test-Check '上り：-KeepSession → 成功しても手元のかごを残す' { (Test-Path -LiteralPath "$($script:lfEnv[0])\out\a.zip") -and $script:log -match '手元のかごは残しています' }
        Remove-KeptSession

        $script:FakeScpUp = 1
        Invoke-Lfscp . ec2-dev:~/in
        Test-Check '上り：運搬に失敗 → 3 回（2 回目からは前に半端なコピー先を消す）、land しない、手元のかごを残して運び直しのコマンド' {
            @(Get-Calls scp '.').Count -eq 3 -and @(Get-Calls ssh '^rm -rf -- /tmp/lfscp-ec2-user-').Count -eq 2 -and
            @(Get-Calls ssh ' land ').Count -eq 0 -and (Test-Path -LiteralPath "$($script:lfEnv[0])\out\a.zip") -and $script:log -match '運び直すとき'
        }
        Remove-KeptSession
        $script:FakeSshRm = 1
        Invoke-Lfscp . ec2-dev:~/in
        Test-Check '上り：半端なコピー先を消せない → そこで試すのをやめる（1 段深く入れない）' {
            @(Get-Calls scp '.').Count -eq 1 -and @(Get-Calls ssh '^rm ').Count -eq 1 -and @(Get-Calls ssh ' land ').Count -eq 0 -and
            (Test-Path -LiteralPath "$($script:lfEnv[0])\out") -and $script:log -match '試すのをやめます'
        }
        Remove-KeptSession
        $script:FakeScpUp = 0
        $script:FakeSshRm = 0

        foreach ($pair in @(@(1, '着地に失敗'), @(127, 'git pull'), @(255, '接続できません'))) {
            $script:FakeSshLand = $pair[0]
            Invoke-Lfscp . ec2-dev:~/in
            $expect = $pair
            Test-Check "上り：land の終了 $($pair[0]) → エラー、手元のかごを残し、やり直しのコマンド" {
                $script:log -match $expect[1] -and (Test-Path -LiteralPath "$($script:lfEnv[0])\out\a.zip") -and $script:log -match '着地をやり直すとき'
            }
            Remove-KeptSession
        }
        $script:FakeSshLand = 0

        $script:FakeLfExit = 2
        Invoke-Lfscp . ec2-dev:~/in
        Test-Check '上り：lf が異常終了 → エラー、接続しない、手元のセッションを消す' {
            $script:log -match 'lf が異常終了' -and (Test-NoConnect) -and -not (Test-Path -LiteralPath $script:lfEnv[0])
        }
        $script:FakeLfExit = 0

        $script:lfArgs = @()
        Invoke-Lfscp nonexistent ec2-dev:~/in
        Test-Check '上り：手元の元が無い → エラー、lf を開かず接続しない' { $script:log -match '元がありません' -and $script:lfArgs.Count -eq 0 -and (Test-NoConnect) }

        $lfDef = ${function:lf}
        Remove-Item -LiteralPath function:lf
        Invoke-Lfscp . ec2-dev:~/in
        Set-Item -LiteralPath function:lf -Value $lfDef
        Test-Check '上り：lf 関数が無い → 手元の lf が要ると出して止める' { $script:log -match '手元の lf が要ります' -and $script:calls.Count -eq 0 }

        function Get-RayrcSshHost { 'e' }
        Invoke-Lfscp :~/w .
        Remove-Item -LiteralPath function:Get-RayrcSshHost
        Test-Check 'lfscp：fzf で選んだ Host が 1 文字 → scp.exe がドライブと読むので拒否' { $script:log -match '1 文字のホスト名' -and (Test-NoConnect) }
        $script:FakeLfPack = @()
    }
    finally {
        Pop-Location
    }

    ## ---------- lfscp.ps1 pack ----------
    $script:packScript = Join-Path $script:ctl 'lfscp.ps1'
    $script:sysTar = Join-Path $env:SystemRoot 'System32\tar.exe'
    $env:GIT_AUTHOR_NAME = 't'
    $env:GIT_AUTHOR_EMAIL = 't@example.com'
    $env:GIT_COMMITTER_NAME = 't'
    $env:GIT_COMMITTER_EMAIL = 't@example.com'
    $f = Join-Path $script:tmp 'f'

    function New-TestRepo { # <path> : コミット 1 つのリポジトリを作る
        param([string]$Path)
        New-Item -ItemType Directory -Force -Path (Join-Path $Path 'sub') | Out-Null
        & git init -q -b main $Path 2>$null
        Set-Content -LiteralPath (Join-Path $Path 'a.txt') -Value 'a'
        Set-Content -LiteralPath (Join-Path $Path 'sub\b.txt') -Value 'b'
        & git -C $Path -c core.autocrlf=false add -A 2>$null
        & git -C $Path commit -q -m init 2>$null
    }
    function New-TestSession { # <case> : 空のセッションを作り $script:sess に入れる
        param([string]$Case)
        $script:sess = Join-Path $script:tmp "sess_$Case"
        New-Item -ItemType Directory -Force -Path (Join-Path $script:sess 'out'), (Join-Path $script:sess 'meta\work') | Out-Null
    }
    function Invoke-PackAgain { # <args...> : 今のセッションで pack を実行して $script:code と $script:log を残す
        $saved = $env:LFSCP_SESSION
        $env:LFSCP_SESSION = $script:sess
        try {
            $out = & pwsh -NoProfile -File $script:packScript pack @args 2>&1
            $script:code = $LASTEXITCODE
        }
        finally {
            $env:LFSCP_SESSION = $saved
        }
        $script:log = (@($out) | ForEach-Object { "$_" }) -join "`n"
    }
    function Invoke-Pack { # <case> <args...> : 新しいセッションで pack する
        $case, $rest = $args
        New-TestSession $case
        Invoke-PackAgain @rest
    }
    function Get-OutCount { @(Get-ChildItem -LiteralPath (Join-Path $script:sess 'out') -Force).Count }
    function Test-WorkClean { @(Get-ChildItem -LiteralPath (Join-Path $script:sess 'meta\work') -Force).Count -eq 0 }
    function Test-Out { param([string]$Name) Test-Path -LiteralPath (Join-Path (Join-Path $script:sess 'out') $Name) -PathType Leaf }
    function Get-OutPath { param([string]$Name) Join-Path (Join-Path $script:sess 'out') $Name }
    function Get-TarList { param([string]$Name) @(& $script:sysTar -tf (Get-OutPath $Name) 2>$null) }

    ## fixtures
    New-TestRepo (Join-Path $f 'r1')
    New-TestRepo (Join-Path $f 'r2')
    New-TestRepo (Join-Path $f 'p1\same')
    New-TestRepo (Join-Path $f 'p2\same')
    New-TestRepo (Join-Path $f '.q1\.dotrepo')
    New-TestRepo (Join-Path $f '.q2\dotrepo')
    New-TestRepo (Join-Path $f '日本語repo')
    New-Item -ItemType Directory -Force -Path (Join-Path $f 'plain') | Out-Null
    Set-Content -LiteralPath (Join-Path $f 'plain\x.txt') -Value 'x'
    New-Item -ItemType Directory -Force -Path (Join-Path $f 'empty') | Out-Null
    & git init -q -b main (Join-Path $f 'empty') 2>$null

    ## 共通部分
    $script:sess = Join-Path $script:tmp 'nosession'
    $saved = $env:LFSCP_SESSION
    $env:LFSCP_SESSION = ''
    $out = & pwsh -NoProfile -File $script:packScript pack git-bundle (Join-Path $f 'r1') 2>&1
    $script:code = $LASTEXITCODE
    $env:LFSCP_SESSION = $saved
    $script:log = (@($out) | ForEach-Object { "$_" }) -join "`n"
    Test-Check 'pack：LFSCP_SESSION が無い → 1' { $script:code -eq 1 -and $script:log -match 'LFSCP_SESSION' }

    Invoke-Pack unknown no-such-format (Join-Path $f 'r1')
    Test-Check 'pack：知らない形式 → 1' { $script:code -eq 1 -and $script:log -match '知らない形式' }
    Invoke-Pack traversal '..\lfscp' (Join-Path $f 'r1')
    Test-Check 'pack：形式名にパスを入れる → 1' { $script:code -eq 1 -and $script:log -match '知らない形式' }

    ## git-bundle
    Invoke-Pack one git-bundle (Join-Path $f 'r1')
    Test-Check 'git-bundle：1 件、list-heads で読める、meta\work は空' {
        $script:code -eq 0 -and (Get-OutCount) -eq 1 -and (Test-Out 'r1.bundle') -and (Test-WorkClean) -and
        $(& git bundle list-heads (Get-OutPath 'r1.bundle') *> $null; $LASTEXITCODE -eq 0)
    }
    Test-Check 'manifest：名前<TAB>形式<TAB>元の絶対パス、UTF-8（BOM なし）、LF' {
        $bytes = [System.IO.File]::ReadAllBytes((Join-Path $script:sess 'meta\manifest.tsv'))
        $text = [System.Text.Encoding]::UTF8.GetString($bytes)
        $bytes[0] -ne 0xEF -and $text -notmatch "`r" -and $text -eq "r1.bundle`tgit-bundle`t$(Join-Path $f 'r1')`n"
    }
    Invoke-Pack samerepo git-bundle (Join-Path $f 'r1\a.txt') (Join-Path $f 'r1\sub\b.txt') (Join-Path $f 'r1\sub')
    Test-Check 'git-bundle：同じリポジトリのファイル・フォルダ → 1 件' { $script:code -eq 0 -and (Get-OutCount) -eq 1 -and (Test-Out 'r1.bundle') }
    Invoke-Pack mixed git-bundle (Join-Path $f 'r1') (Join-Path $f 'plain') (Join-Path $f 'nonexistent')
    Test-Check 'git-bundle：混在 → リポジトリ分だけ作り、理由を出して 1' {
        $script:code -eq 1 -and (Get-OutCount) -eq 1 -and ([regex]::Matches($script:log, '飛ばします')).Count -eq 2 -and $script:log -match '（リポジトリではない）'
    }
    Invoke-Pack emptyrepo git-bundle (Join-Path $f 'empty') (Join-Path $f 'r2')
    Test-Check 'git-bundle：コミットの無いリポジトリは失敗して飛ばし、ほかは作る。work は空' {
        $script:code -eq 1 -and (Get-OutCount) -eq 1 -and (Test-Out 'r2.bundle') -and (Test-WorkClean) -and $script:log -match '作成に失敗したので飛ばします'
    }
    Invoke-Pack japanese git-bundle (Join-Path $f '日本語repo')
    Test-Check 'git-bundle：日本語の名前 → そのままの名前、manifest も UTF-8' {
        $script:code -eq 0 -and (Test-Out '日本語repo.bundle') -and
        [System.IO.File]::ReadAllText((Join-Path $script:sess 'meta\manifest.tsv'), [System.Text.Encoding]::UTF8) -match '^日本語repo\.bundle'
    }

    ## 名前
    Invoke-Pack samename git-bundle (Join-Path $f 'p1\same') (Join-Path $f 'p2\same')
    Test-Check '名前：別の元で同じ base → 2 つ目は <親>_<名前>' { $script:code -eq 0 -and (Test-Out 'same.bundle') -and (Test-Out 'p2_same.bundle') }
    Invoke-PackAgain git-bundle (Join-Path $f 'p1\same') (Join-Path $f 'p2\same')
    Test-Check '名前：同じ元を押し直す → 置き換えて件数は変わらない' {
        $script:code -eq 0 -and (Get-OutCount) -eq 2 -and ([regex]::Matches($script:log, '（置き換え）')).Count -eq 2 -and
        @([System.IO.File]::ReadAllLines((Join-Path $script:sess 'meta\manifest.tsv'))).Count -eq 2
    }
    New-TestRepo (Join-Path $f 'p3\same')
    Invoke-PackAgain git-bundle (Join-Path $f 'p3\same')
    Test-Check '名前：<親>_ も重なる → p3_same' { $script:code -eq 0 -and (Test-Out 'p3_same.bundle') }
    New-TestRepo (Join-Path $f 'p4\p2\same')
    Invoke-PackAgain git-bundle (Join-Path $f 'p4\p2\same')
    Test-Check '名前：<親>_<名前> が別の元で使用中 → <親>_<名前>_2' { $script:code -eq 0 -and (Test-Out 'p2_same_2.bundle') -and (Get-OutCount) -eq 4 }

    Invoke-Pack reuse git-bundle (Join-Path $f 'p1\same')
    Remove-Item -LiteralPath (Get-OutPath 'same.bundle')
    Invoke-PackAgain git-bundle (Join-Path $f 'p2\same')
    Invoke-PackAgain git-bundle (Join-Path $f 'p1\same')
    Test-Check '名前：かごで消した名前を別の元が使う → 押し直しても他方を消さない' {
        $script:code -eq 0 -and (Get-OutCount) -eq 2 -and (Test-Out 'same.bundle') -and (Test-Out 'p1_same.bundle') -and
        [System.IO.File]::ReadAllText((Join-Path $script:sess 'meta\manifest.tsv')).Contains("same.bundle`tgit-bundle`t$(Join-Path $f 'p2\same')`n")
    }
    Invoke-Pack dotname git-bundle (Join-Path $f '.q1\.dotrepo') (Join-Path $f '.q2\dotrepo')
    Test-Check '名前：先頭の . を外す（親も）' { $script:code -eq 0 -and (Test-Out 'dotrepo.bundle') -and (Test-Out 'q2_dotrepo.bundle') -and (Get-OutCount) -eq 2 }

    ## git-archive
    $sha = "$(& git -C (Join-Path $f 'r1') rev-parse --short HEAD)"
    Set-Content -LiteralPath (Join-Path $f 'r1\untracked.txt') -Value 'u'
    Invoke-Pack archive git-archive (Join-Path $f 'r1') (Join-Path $f 'r1\sub') (Join-Path $f 'r1\sub\b.txt')
    Test-Check 'git-archive：リポジトリ・サブフォルダ・ファイル → リポジトリ全体の 1 件、work は空' {
        $script:code -eq 0 -and (Get-OutCount) -eq 1 -and (Test-Out "r1-$sha.tar.gz") -and (Test-WorkClean)
    }
    Test-Check 'git-archive：中身は <repo>-<sha>/ の下に追跡ファイルだけ' {
        ((Get-TarList "r1-$sha.tar.gz" | Sort-Object) -join ',') -eq (@("r1-$sha/", "r1-$sha/a.txt", "r1-$sha/sub/", "r1-$sha/sub/b.txt") -join ',')
    }
    Test-Check 'git-archive：未コミットがあると警告' { $script:log -match '未コミットの変更：1 件（アーカイブには含まれない）' }
    Remove-Item -LiteralPath (Join-Path $f 'r1\untracked.txt')
    Add-Content -LiteralPath (Join-Path $f 'r1\a.txt') -Value 'more'
    & git -C (Join-Path $f 'r1') commit -qam more 2>$null
    $sha2 = "$(& git -C (Join-Path $f 'r1') rev-parse --short HEAD)"
    Invoke-PackAgain git-archive (Join-Path $f 'r1\a.txt')
    Test-Check 'git-archive：コミットを足して押し直す → 古い sha が消え、新しい 1 件だけ' {
        $script:code -eq 0 -and (Get-OutCount) -eq 1 -and (Test-Out "r1-$sha2.tar.gz") -and $script:log -match '（置き換え）'
    }
    Invoke-Pack archnorepo git-archive (Join-Path $f 'plain') (Join-Path $f 'empty')
    Test-Check 'git-archive：リポジトリでない・コミットが無い → 飛ばして 1' {
        $script:code -eq 1 -and (Get-OutCount) -eq 0 -and $script:log -match '（リポジトリではない）' -and $script:log -match '（コミットが無い）'
    }
    Invoke-Pack archdot git-archive (Join-Path $f '.q1\.dotrepo')
    Test-Check 'git-archive：先頭の . を外した名前と --prefix' {
        $n = @(Get-ChildItem -LiteralPath (Join-Path $script:sess 'out') -Filter 'dotrepo-*.tar.gz')
        $script:code -eq 0 -and $n.Count -eq 1 -and (Get-TarList $n[0].Name) -contains "$($n[0].Name -replace '\.tar\.gz$', '')/a.txt"
    }

    ## tar / zip
    foreach ($d in 'sp ace', 'sp ace2', '.hidden', '-dash', '日本語 dir') {
        New-Item -ItemType Directory -Force -Path (Join-Path $f "files\$d") | Out-Null
    }
    Set-Content -LiteralPath (Join-Path $f 'files\sp ace\f1') -Value '1'
    Set-Content -LiteralPath (Join-Path $f 'files\sp ace2\f2') -Value '2'
    Set-Content -LiteralPath (Join-Path $f 'files\.hidden\h') -Value 'h'
    Set-Content -LiteralPath (Join-Path $f 'files\-dash\d') -Value 'd'
    Set-Content -LiteralPath (Join-Path $f 'files\日本語 dir\ファイル.txt') -Value 'j'
    Set-Content -LiteralPath (Join-Path $f 'files\.env') -Value 'e'
    Set-Content -LiteralPath (Join-Path $f 'files\single.txt') -Value 't'

    foreach ($pair in @(@('tar-gz', '.tar.gz'), @('tar-bz2', '.tar.bz2'), @('tar-xz', '.tar.xz'), @('zip', '.zip'))) {
        $fmt, $ext = $pair
        Invoke-Pack $fmt $fmt (Join-Path $f 'files\sp ace') (Join-Path $f 'files\sp ace2') (Join-Path $f 'files\single.txt') (Join-Path $f 'files\.hidden') (Join-Path $f 'files\-dash')
        Test-Check "${fmt}：空白入り 2 つ・ファイル・隠しフォルダ・- で始まる名前 → 5 件、中身は <base>/ の下、. は名前から外れる、work は空" {
            $script:code -eq 0 -and (Get-OutCount) -eq 5 -and (Test-Out "sp ace$ext") -and (Test-Out "sp ace2$ext") -and
            (Test-Out "single.txt$ext") -and (Test-Out "hidden$ext") -and (Test-Out "-dash$ext") -and (Test-WorkClean) -and
            (Get-TarList "sp ace$ext") -contains 'sp ace/f1' -and (Get-TarList "hidden$ext") -contains '.hidden/h' -and
            (Get-TarList "-dash$ext") -contains '-dash/d'
        }
    }

    Invoke-Pack zipjp zip (Join-Path $f 'files\日本語 dir')
    ## .NET の ZipArchive は印が無くても既定のコードページで読めてしまうことがあるので、
    ## 最初のローカルヘッダー（PK\3\4）の汎用フラグ（bit 11 = UTF-8）と名前のバイト列を直接見る
    Test-Check 'zip：日本語の名前を UTF-8（印付き）で入れる（Linux の unzip で化けない）' {
        $b = [System.IO.File]::ReadAllBytes((Get-OutPath '日本語 dir.zip'))
        $flags = [System.BitConverter]::ToUInt16($b, 6)
        $nameLen = [System.BitConverter]::ToUInt16($b, 26)
        $name = [System.Text.Encoding]::UTF8.GetString($b, 30, $nameLen)
        $script:log += "`nflags: $flags name: $name"
        $script:code -eq 0 -and $b[0] -eq 0x50 -and $b[1] -eq 0x4B -and $b[2] -eq 3 -and $b[3] -eq 4 -and
        ($flags -band 0x800) -ne 0 -and $name -eq '日本語 dir/'
    }

    Invoke-Pack zipagain zip (Join-Path $f 'files\sp ace')
    Set-Content -LiteralPath (Join-Path $f 'files\sp ace\f3') -Value '3'
    Invoke-PackAgain zip (Join-Path $f 'files\sp ace')
    Remove-Item -LiteralPath (Join-Path $f 'files\sp ace\f3')
    Invoke-PackAgain zip (Join-Path $f 'files\sp ace')
    Test-Check 'zip：3 回作っても項目数が増えない（追記されない）' { $script:code -eq 0 -and (Get-TarList 'sp ace.zip').Count -eq 2 }

    Invoke-Pack tarmissing tar-gz (Join-Path $f 'files\nonexistent') ([System.IO.Path]::GetPathRoot($f))
    Test-Check 'tar-gz：存在しないパスとドライブの最上位 → 飛ばして 1' {
        $script:code -eq 1 -and (Get-OutCount) -eq 0 -and $script:log -match '（存在しない）' -and $script:log -match '対象にできない'
    }

    ## tar.exe の選び方
    ## System32 以外の tar.exe（Git for Windows の usr\bin、Scoop など）を探す
    $gnuTar = @(Get-Command -CommandType Application tar -All -ErrorAction SilentlyContinue |
            Where-Object { $_.Source -and $_.Source -ne $script:sysTar } | ForEach-Object { $_.Source }) +
        @(Join-Path $env:ProgramFiles 'Git\usr\bin\tar.exe') |
        Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
    $gnuDir = if ($gnuTar) { Split-Path -Parent $gnuTar } else { $null }
    if ($gnuDir) {
        $savedPath = $env:PATH
        $env:PATH = "$gnuDir;$env:PATH"
        try {
            Invoke-Pack gnutar tar-gz (Join-Path $f 'files\sp ace')
        }
        finally {
            $env:PATH = $savedPath
        }
        Test-Check "tar：PATH の先頭に別の tar（$gnuTar）がいても System32\tar.exe を使う" {
            $script:code -eq 0 -and (Test-Out 'sp ace.tar.gz')
        }
    }
    else {
        Write-Host 'skip tar：PATH の先頭に別の tar（System32 以外の tar.exe が見つからない）'
    }

    ## bz2lib / liblzma を持たない tar.exe（偽物：--version だけ答える）
    $fakeTar = Join-Path $script:tmp 'fake tar.cmd'
    Set-Content -LiteralPath $fakeTar -Encoding ascii -Value "@echo bsdtar 3.0.0 - libarchive 3.0.0 zlib/1.2.13`r`n@exit /b 0"
    foreach ($pair in @(@('tar-bz2', 'bz2lib'), @('tar-xz', 'liblzma'))) {
        $fmt, $lib = $pair
        $env:LFSCP_TAR = $fakeTar
        try {
            Invoke-Pack "no$lib" $fmt (Join-Path $f 'files\sp ace')
        }
        finally {
            Remove-Item Env:\LFSCP_TAR
        }
        Test-Check "${fmt}：tar.exe が $lib を持たない → 必要なものがない、1、out\ は無傷" {
            $script:code -eq 1 -and (Get-OutCount) -eq 0 -and (Test-WorkClean) -and $script:log -match "必要なものがない：$lib"
        }
    }

    ## raw
    New-Item -ItemType Directory -Force -Path (Join-Path $f 'other'), (Join-Path $f 'c\other') | Out-Null
    foreach ($p in 'other\single.txt', 'other\.env', 'c\other\single.txt') {
        Set-Content -LiteralPath (Join-Path $f $p) -Value $p
    }
    Invoke-Pack raw raw (Join-Path $f 'files\single.txt') (Join-Path $f 'files\.env') (Join-Path $f 'files\sp ace')
    Test-Check 'raw：ファイルはそのまま（ハッシュ一致）、.env も名前そのまま、フォルダは理由を出して飛ばす' {
        $script:code -eq 1 -and (Get-OutCount) -eq 2 -and (Test-WorkClean) -and
        [Convert]::ToBase64String([System.IO.File]::ReadAllBytes((Get-OutPath 'single.txt'))) -eq
        [Convert]::ToBase64String([System.IO.File]::ReadAllBytes((Join-Path $f 'files\single.txt'))) -and
        (Test-Out '.env') -and $script:log -match 'フォルダは tt で取れない'
    }
    Invoke-PackAgain raw (Join-Path $f 'other\single.txt') (Join-Path $f 'other\.env') (Join-Path $f 'c\other\single.txt')
    Test-Check 'raw：別の元で同じ名前 → <親>_<名前>（. も残す）、さらに重なれば _2 は拡張子の前' {
        $script:code -eq 0 -and (Test-Out 'other_single.txt') -and (Test-Out 'other_.env') -and (Test-Out 'other_single_2.txt')
    }

    ## help
    $script:log = (@(& pwsh -NoProfile -File $script:packScript help 2>&1) | ForEach-Object { "$_" }) -join "`n"
    $script:code = $LASTEXITCODE
    Test-Check 'help → キーの一覧' { $script:code -eq 0 -and $script:log -match '(?m)^  tb  git-bundle' }
}
finally {
    Remove-Item -LiteralPath $script:tmp -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ''
Write-Host "pass: $script:pass, fail: $script:fail"
if ($script:fail -gt 0) {
    exit 1
}
exit 0
