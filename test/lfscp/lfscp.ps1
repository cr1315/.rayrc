######################################################################
#
# src/10_viewer/48_lfscp の Windows 側のテスト
#   main.ps1：引数の判定と段取り。ssh.exe / scp.exe は同じ名前の関数で偽物に差し替える
#             （PowerShell は関数をアプリケーションより先に解決する）。接続はしない
#   usage: pwsh -NoProfile -File test/lfscp/lfscp.ps1
#          powershell -NoProfile -File test/lfscp/lfscp.ps1   （5.1 でも main.ps1 は動くこと）
#
######################################################################

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$script:root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).ProviderPath
$script:ctl = Join-Path $script:root 'src\10_viewer\48_lfscp'
$script:tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("lfscptest-{0}" -f [guid]::NewGuid().ToString('N').Substring(0, 8))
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

    ## ---------- lfscp：偽の ssh.exe / scp.exe ----------
    ##   FakeSshT：ssh.exe -t の終了コード。FakeScp：scp.exe がコピー先に置くファイル名（$null なら失敗）
    $script:calls = @()
    $script:FakeSshT = 0
    $script:FakeScp = @('a.bundle')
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
        $global:LASTEXITCODE = 0
    }
    function scp.exe {
        $script:calls += , (@('scp') + $args)
        $to = $args[-1]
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
    function Invoke-Lfscp {
        $script:calls = @()
        $ev = $null
        $out = lfscp @args -ErrorVariable ev -ErrorAction SilentlyContinue 6>&1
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
    }
    finally {
        Pop-Location
    }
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
