# atc（Go 版の atlassian-tools、https://github.com/cr1315/atlassian-tools）を GitHub のリリースから libs/bin に置く
#   bash / zsh の install.sh と同じく、毎回最新のリリースで置き換える
#   Scoop の manifest ができたら __rayrc_scoop_install に置き換える（D2）
# asset 名は版を含むので、まず latest/download/checksums.txt（版のない名前で最新に飛ぶ）から名前と sha256 を取る。
#   GitHub API を使わないので rate limit に掛からない
# & { } の中で動かす：$ProgressPreference と作業用の変数をこのセッションに残さない
& {
  $ProgressPreference = 'SilentlyContinue'   # 5.1 の Invoke-WebRequest / Expand-Archive は進捗表示で極端に遅くなる

  $arch = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
  $arch = switch ($arch) { 'AMD64' { 'amd64' } 'ARM64' { 'arm64' } }
  if ($env:OS -ne 'Windows_NT' -or -not $arch) {
    Write-Warning "[rayrc] could not retrieve binary for atc"
    return
  }

  $base = 'https://github.com/cr1315/atlassian-tools/releases/latest/download'
  $work = Join-Path ([IO.Path]::GetTempPath()) ("rayrc_atc_" + [guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Force -Path $work | Out-Null
  try {
    $sums = Join-Path $work 'checksums.txt'
    $zip  = Join-Path $work 'atc.zip'
    ## ダウンロードの一時的な失敗は __rayrc_retry でやり直す（Scoop と同じ）
    $ok = __rayrc_retry {
      try {
        Invoke-WebRequest -UseBasicParsing -Uri "$base/checksums.txt" -OutFile $sums -ErrorAction Stop
        # 行の形：<sha256>  atc_<版>_windows_<arch>.zip
        $m = Select-String -LiteralPath $sums -Pattern "^([0-9a-f]{64})\s+(atc_\S+_windows_$arch\.zip)$" | Select-Object -First 1
        if (-not $m) { return $false }
        $sha, $name = $m.Matches[0].Groups[1].Value, $m.Matches[0].Groups[2].Value
        Invoke-WebRequest -UseBasicParsing -Uri "$base/$name" -OutFile $zip -ErrorAction Stop
        (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -eq $sha   # -eq は大文字・小文字を区別しない
      }
      catch { $false }
    }
    if (-not $ok) {
      Write-Warning "[rayrc] failed to download atc"
      return
    }

    try {
      Expand-Archive -LiteralPath $zip -DestinationPath (Join-Path $work 'x') -Force -ErrorAction Stop
      $exe = @(Get-ChildItem -LiteralPath (Join-Path $work 'x') -Recurse -File -Filter 'atc.exe')[0]
      if (-not $exe) { throw 'atc.exe not found in the archive' }
      # 実行中の atc.exe は上書きできない（そのときは警告だけ出し、前の版が残る）
      Copy-Item -LiteralPath $exe.FullName -Destination (Join-Path $__rayrc_bin_dir 'atc.exe') -Force -ErrorAction Stop
    }
    catch {
      Write-Warning "[rayrc] failed to install atc: $_"
    }
  }
  finally {
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
  }
}
