# lfscp v2 指示書（scp 形式の引数と上り方向）

Dec 4, 2026 · @Taihang Lei · 対象：rayrc 7776410 の 48\_lfscp

## 結論と違和感

考え方はこれで閉じる。lf と pack は**元の側**で動き、**先**は最終のフォルダとして扱う。運ぶ向きが変わっても、変わるのは「どちらの側で lf を開くか」と「どちら向きに scp するか」だけである。違和感は 3 点あるが、どれも設計を止めるものではない。

1. **上りは「そんなに大変じゃない」に入らない。** 下りの引数の変更は main.ps1 だけの小さな作業で済む。上りでは、手元（Windows）の lf の中で pack を動かす必要がある。ところが今の pack は bash で書かれていて、Windows の lf のシェルは pwsh（lfrc.windows）である。だから pack と 7 形式を PowerShell で書き直すことになり、v1 のリモート側と同じくらいの量になる。契約（キー、名前の付け方、かごの形、manifest）は揃え、仕組みは Windows の流儀に従う。下りと上りでフェーズを分ける
2. **ドライブ文字のコロン。** `C:\work` も「コロンを含む」ので、そのままでは `C` というホストに見える。1 文字＋コロンはドライブとして扱う（scp.exe 自身と同じ扱い）。そのため、1 文字のホスト名は使えなくなる
3. **先は常にフォルダ。** scp は、存在しない先を「その名前に改名してコピー」と解釈する。lfscp は「無ければ作って、その中に入れる」に固定する。scp の見た目に合わせたうえで、ここだけは意図して違う挙動にしているので、usage に明記する

## 新しい引数の契約

位置引数は 2 つで、どちらも必須。左が元、右が先で、**ちょうど片方**に `host:` を付ける。

```powershell
lfscp [-Source] <元> [-Destination] <先> [-RayrcDir <string>] [-KeepSession]

lfscp ec2-dev: .                    # 下り：リモートの ~ から lf、カレントへ
lfscp ec2-dev:~/work C:\tmp\in      # 下り：~/work から lf、C:\tmp\in へ（無ければ作る）
lfscp ec2:~/work .\out              # 下り：ec2 は部分一致なので fzf で選ぶ
lfscp :~/work .                     # 下り：ホストを fzf で選ぶ
lfscp . ec2-dev:~/in                # 上り：手元のカレントから lf、リモートの ~/in へ
```

**判定（`Split-LfscpEndpoint`、上から順に見る）**

| 形 | 扱い | 例 |
| --- | --- | --- |
| `^[A-Za-z]:([\\/]\|$)` | 手元（ドライブ） | `C:\work`、`D:` |
| `^\\\\` | 手元（UNC） | `\\server\share` |
| `^([^:/\\]*):(.*)$` | リモート。左がホスト、右がパス | `ec2-dev:~/work`、`ec2-user@10.0.0.5:` |
| それ以外 | 手元 | `.`、`.\out`、`~\Downloads` |

- **ホスト**は今の `Get-RayrcSshHost` に渡す。完全一致ならそのまま使い、部分一致なら fzf で選び、どれにも当たらなければ値をそのまま使う。空（`:path`）なら全件から fzf で選ぶ。`user@host` は当たらないのでそのまま ssh に渡り、そのまま動く。IPv6 の `[::1]:` は扱わない
- **リモートのパス**は空なら `~` にする（scp と同じ）。今の安全パターン `^[A-Za-z0-9~/._-]+$` で検査し、`~` はリモートのシェルに展開させる
- **元**はフォルダでもファイルでもよく、lf の開始位置になる（ファイルなら親フォルダで開き、カーソルをそのファイルに置く）。手元の元が無ければエラーにする
- **先**は常にフォルダとして扱う。手元なら `New-Item -ItemType Directory -Force`、リモートなら `mkdir -p` で作る。同じ名前のファイルがあればエラーにする

**エラーにする組み合わせ**：両方に `host:` がある（リモート同士）、どちらにも無い（手元同士）、引数が 2 つでない。`Mandatory` は付けず、自分で検査して usage を出す（PowerShell の対話プロンプトを出さない）。旧形式の `lfscp ec2-dev` は「引数が 1 つ」として弾き、`lfscp ec2-dev: .` の形を案内する。

**廃止する引数**：`-HostFilter` / `-StartDir` / `-To`（意味が位置引数に移る）。`-KeepRemote` は、上りでは手元のかごを指すので `-KeepSession` に改め、`-KeepRemote` は別名として残す。別名 `scp-lf` はそのまま。

## 二方向の流れ

&#91;embedded content: lfscp v2 · 下りと上り\]

かごは元の側に置く。下りならリモートの `/tmp`、上りなら手元の `%TEMP%` で、どちらも `out/` と `meta/work/` の同じ形を取る。下りの接続は ssh -t・scp・rm の 3 回、上りは scp・land の 2 回。

## 下り（EC2 → 手元）の変更点

流れは v1 のままで、引数の受け方と先の作り方だけが変わる。リモートのセッション、t 系のキー、取得と後片付けには手を入れない。

**main.ps1**

- `Split-LfscpEndpoint` で 2 つを分ける。元がリモートなら下り
- `$StartDir` は元のパス（空なら `~`）、`$sshHost` は元のホストを `Get-RayrcSshHost` に通したもの
- 先は `New-Item -ItemType Directory -Force` で作ってから `Resolve-Path` する。v1 の「保存先のフォルダがありません」は消す
- ステージング `.lfscp-<ID>` → 先へ移す、上書きの印、一覧はそのまま
- `Invoke-LfscpFetch` は上りでも使えるように `Invoke-LfscpCopy -From <scp の元> -To <scp の先>` に一般化する。ステージング先が「まだ無い名前」であること、再試行 3 回、成功の判定（下りは `Test-Path`、上りは scp の終了コードのみ）はそのまま

**リモートの lfscp（bash）**

- `-s` にファイルも受ける。今は `[[ -d "$start_dir" ]]` で弾いているので、`-e` に緩める。lf にファイルのパスを渡すと、親フォルダで開いてカーソルがそのファイルに乗る（lf の仕様。実機で確認）
- help の「q 終了（かごの中身が手元へ運ばれる）」を「送り先へ運ばれる」に直す（上りと共通の文言にする）

## 上り：Windows の pack

手元の lf でも、bash 版と同じキーで同じかごを作る。中身は PowerShell で書き直し、契約は bash 版をそのまま写す。

**bash 版を使い回さない理由**

| 案 | 止まる理由 |
| --- | --- |
| Git Bash で今の `lfscp pack` を動かす | `C:\` と `/c/` のパス変換が要る。zip が無い。PATH の tar（GNU tar）は `C:\x.tar.gz` を「ホスト C」と読む |
| WSL で動かす | `/mnt/c` 越しの I/O が遅い。lf.exe と wsl.exe の間でパスを訳す層が要る |
| PowerShell に移す（採用） | lf.exe のシェルが pwsh なので、そのまま呼べる。git と `tar.exe`（bsdtar）は Windows に標準で揃っている |

**ファイル**（bash 版の隣に、同じ名前で置く）

- `lfscp.ps1`：`pack <形式> <パス>...` と `help`。lf が `pwsh -NoProfile` で起こすので、rayrc の関数に頼らない自己完結のスクリプトにする
- `lib.ps1`：名前付け、manifest、先頭の `.` 外し、衝突時の名前選び、サイズ表記、リポジトリの割り出し
- `formats/<形式>.ps1`：bash 版と同じ関数名（`__lfscp_fmt_requires` / `resolve` / `name` / `info` / `create` / `verify`）
- `session.windows.lfrc`：pwsh 用の t 系キー

**揃える契約**：手順 1〜9 と終了コード（1 件でも失敗すれば 1）。`manifest.tsv` の `名前<TAB>形式<TAB>元の絶対パス`（UTF-8、BOM なし、LF）。名前の規則（raw 以外は先頭の `.` を外す、`<親>_`、raw の `_2` は拡張子の前）。作業ファイル → 検証 → `out/` へ移し、古いものは最後に消す。

| 形式 | 作り方 | 検証 |
| --- | --- | --- |
| git-archive | `git -C <top> archive --format=tar.gz --prefix=<stem>/ -o <work> HEAD` | `tar.exe -tf` |
| git-bundle | `git -C <top> bundle create <work> --all` | `git bundle verify` |
| tar-gz / tar-bz2 / tar-xz | `tar.exe -czf` / `-cjf` / `-cJf` `<work> -C <親> <base>` | `tar.exe -tf` |
| zip | `tar.exe --format zip -cf <work> -C <親> <base>` | `tar.exe -tf` |
| raw | `Copy-Item` | `Get-FileHash` で元と比べる |

**落とし穴**

- **tar は `$env:SystemRoot\System32\tar.exe` をフルパスで呼ぶ。** PATH の先頭に Git for Windows や Scoop の GNU tar がいると、上の「ホスト C」問題を踏む
- **bz2 と xz は bsdtar のビルド次第。** `tar.exe --version` に `bz2lib` / `liblzma` が出るかで requires を判定する（未確認）。無ければその形式だけ「必要なものが無い」で止める
- **バイナリを PowerShell のパイプやリダイレクトに通さない。** 5.1 は UTF-16 にして壊す。git は `-o`、tar は `-f` で直接ファイルに書かせる
- **外部コマンドの成否は `$LASTEXITCODE` で見る。** `$ErrorActionPreference = 'Stop'` は native コマンドの失敗では止まらない

**session.windows.lfrc**（lfrc.windows の後に `source` される）

```
map t
cmd lfscp-ta !& $env:LFSCP_SELF pack git-archive @($env:fx -split "`n")
cmd lfscp-tb !& $env:LFSCP_SELF pack git-bundle  @($env:fx -split "`n")
# tg tj tx tz tt も同じ形
map ta :lfscp-ta; unselect
map tb :lfscp-tb; unselect
# 以下同じ
map t? !& $env:LFSCP_SELF help
```

bash 版のように 1 つの cmd で `$1` を受ける形にしない。pwsh の `-Command` は後ろの引数を命令の文字列に連結するので、引数の渡り方が当てにならない（未確認、実機で確認）。形式ごとに cmd を 1 つ置けば、この問題を避けられる。

**起動**は 48\_lf の `lf` 関数を使い回す。設定の差し替え（`-config lfrc.windows`、previewer、`LF_CONFIG_HOME`）を持つのはあちらなので、ここで二重に持たない。`LFSCP_SESSION` と `LFSCP_SELF` を設定し、`finally` で戻す。

```powershell
lf -command "source '$ctl\session.windows.lfrc'" -command "map go cd '$session\out'" $startPath
```

`lf` 関数が無い（lf.exe が入っていない）ときは「上りには手元の lf が要る」と出して止める。下りは手元の lf が無くても動く。

## 上り：運搬と着地

接続は 2 回。かごを `scp -r` でリモートの `/tmp` へ置き、`lfscp land` が先へ移して後を片付ける。先の作成、上書きの印、ステージングの削除をリモートで 1 回にまとめる。

1. **手元のセッション**：`$env:TEMP\lfscp-<ID>\{out, meta\work}`。ID は下りと同じ形（`yyyyMMdd-HHmmss-<乱数4桁>`）
2. **lf で作る**：前の節のとおり。抜けた時点で `out\` が空なら「かごが空なので、何もしません」と出して終わる（下りの終了 2 と同じ扱い）
3. **運ぶ**：`Invoke-LfscpCopy -From "$session\out" -To "${sshHost}:/tmp/lfscp-<user>-<ID>"`。コピー先がまだ無いので、scp がそのフォルダを作り、中身を入れる（下りと同じ性質）。`<user>` は下りと同じく `ssh.exe -G` から取る
4. **着地**：`ssh.exe <host> '<RayrcDir>/src/10_viewer/48_lfscp/lfscp land -i /tmp/lfscp-<user>-<ID> -d <先>'`
5. **手元の片付け**：`finally` で手元のセッションを消す。運搬か着地に失敗したとき、または `-KeepSession` のときは残し、取り直しのコマンドを出す
6. **一覧**：送ったもの（手元の `out\` から、名前とサイズ）を出す。上書きの印は land の出力に任せる

**`lfscp land`（bash 版に足すサブコマンド）**

```
lfscp land -i <ステージング> -d <先>
  -i  /tmp/lfscp-<英数字 . _ -> に合うこと。自分の持ち物であること
  -d  先のフォルダ。無ければ mkdir -p。同名のファイルがあれば失敗
  中身を 1 件ずつ mv -f で先へ移し、「名前  サイズ  [上書き]」を出す
  最後にステージングを消す。終了コード：0 = 成功、1 = 失敗（ステージングは残り、GC が 24 時間後に拾う）
```

- **先のパス**は Windows 側で安全パターンを通した文字列で、`~` はリモートのシェルが展開する（`-s` と同じ）
- `/tmp` から先へ移すときはファイルシステムをまたぐことが多い。`mv` はコピーしてから消すので原子的ではない。そこで land は、まず先のフォルダ内の一時名 .<名前>.lfscp-part へ mv し、それから本来の名前へ rename する（同じファイルシステム内なので原子的）。途中で切れても、先には完成品か一時名しか残らない
- **ステージングの権限**：scp が作るフォルダはリモートの umask に従い、700 にならない。land が動くまでの数秒、他のユーザーから読める。単一ユーザーの EC2 なら問題にならないと判断した（違えば、先に `ssh` で `mkdir -m 700` する 3 回接続にする）
- GC は名前の形が同じ（`lfscp-*`）なので、取り残しは今の `__lfscp_gc` がそのまま拾う

## 配置・フェーズ・コミット計画

下りだけで先に出し、上りは別のフェーズにする。下りは小さく、すぐ使える。上りの大半は、手元だけで試せる PowerShell の pack である。

```
src/10_viewer/48_lfscp/
  lfscp                  # bash：起動 / pack / help ＋ land（新規）
  lfscp.ps1              # 新規：Windows の pack / help
  lib.sh   lib.ps1       # lib.ps1 は新規
  session.lfrc           # bash 用（変更なし）
  session.windows.lfrc   # 新規：pwsh 用
  formats/
    *.sh                 # 既存の 7 形式
    *.ps1                # 新規：同じ 7 形式
  main.ps1               # lfscp / scp-lf：引数と二方向の段取り
  install.sh             # 変更なし
test/lfscp/lfscp.sh      # land のテストを足す
test/lfscp/lfscp.ps1     # 新規：Windows の pack のテスト（lf を使わず pack を直接呼ぶ）
changelog/<日付>_lfscp_v2/10_requirements.md   # 前回と同じ形で残す
```

移動と振る舞いの変更を混ぜない順にする。

**フェーズ 1：下り**

1. `refactor(lfscp): generalize Invoke-LfscpFetch into Invoke-LfscpCopy`：名前と引数だけを変え、振る舞いは同じにする
2. `feat(lfscp): scp-style <src> <dst> arguments`：`Split-LfscpEndpoint`、先の作成、`-KeepSession`、bash 側の `-s` がファイルを受ける、help の文言。上りの形を渡されたら「上りはまだ無い」と出して止める

**フェーズ 2：上り**

3. `feat(lfscp): add the land subcommand`：bash とそのテスト
4. `feat(lfscp): add the Windows pack`：`lfscp.ps1`、`lib.ps1`、`formats/*.ps1`、`session.windows.lfrc`、`test/lfscp/lfscp.ps1`。まだ main.ps1 からは呼ばない
5. 実機確認：手元の lf で t 系のキーが動き、7 形式すべてで `out\` にでき、検証が通ること
6. `feat(lfscp): upload direction`：main.ps1 の配線。EC2 側は 3 を `git pull` してから使う

## テストと受け入れ条件

**引数の判定（main.ps1。関数として切り出し、PowerShell だけで試す）**

- [ ] `C:\work`、`D:`、`\\server\share`、`.`、`.\out` は手元。`ec2-dev:`、`ec2-dev:~/w`、`:~/w`、`u@10.0.0.5:` はリモート
- [ ] 両方リモート、両方手元、引数 1 つ（旧形式の `lfscp ec2-dev`）は usage を出して止める。旧形式には `lfscp ec2-dev: .` を案内する
- [ ] リモートのパスが空なら `~`。安全パターンの外（空白、`"`、`;`）は拒否する
- [ ] 手元の先が無ければ作る。同名のファイルがあれば止める

**下り（実機）**

- [ ] `lfscp ec2-dev: .` が v1 の `lfscp ec2-dev` と同じ結果になる
- [ ] `lfscp ec2-dev:~/work/a.txt .\new`：lf が `~/work` で開き、カーソルが `a.txt` に乗る。`.\new` が作られて、そこに入る

**Windows の pack（`test/lfscp/lfscp.ps1`、lf を使わない）**

- [ ] 7 形式すべてで `out\` に 1 件でき、検証が通り、`meta\work\` に何も残らない
- [ ] 名前の規則と manifest が bash 版のテストと同じ結果になる（同じ元を 2 回で置き換え、`<親>_`、`.` 外し、raw の `_2`）
- [ ] PATH の先頭に GNU tar を置いても、`System32\tar.exe` が使われる
- [ ] `tar.exe` が bz2 や xz を持たなければ、その形式だけ「必要なものが無い」で終了 1、`out\` は無傷
- [ ] 空白を含むパス（`C:\Users\<名前 空白>\...`）でも作れる

**land（`test/lfscp/lfscp.sh`）**

- [ ] 先が無ければ作り、中身が移り、ステージングが消える
- [ ] 同名を上書きすると印が出る。先に同名のファイルがあれば終了 1、ステージングは残る
- [ ] `-i` がパターン外か、他人の持ち物なら拒否する
- [ ] 一時名 `.<名前>.lfscp-part` が先に残らない（正常時）

**上り（実機）**

- [ ] `lfscp . ec2-dev:~/in`：手元の lf で `ta` と `tz` → q → `~/in` が作られて 2 件入る
- [ ] 何も作らずに q なら、接続せずに終わる
- [ ] 運搬に失敗したら、手元のかごが残り、取り直しのコマンドが出る
- [ ] lf の中で Ctrl-C を押しても、手元のセッションが消える

## 決めたこと・未確認のこと

| 項目 | 決めたこと | 理由 |
| --- | --- | --- |
| 先の意味 | 常にフォルダ。無ければ作る | 「先は最終のパス」という前提。scp の改名の解釈は採らない |
| 1 文字のホスト名 | 使えない | ドライブ文字と区別できない。scp.exe と同じ扱い |
| 手元同士・リモート同士 | 今は拒否 | 手元同士は、上りができればかごを先へ移すだけで済む（数行）。需要が出たら足す |
| `-KeepRemote` | `-KeepSession` に改め、別名で残す | 上りでは残すのが手元のかごになる |
| Windows の pack | PowerShell に移す | 前の節の表のとおり。契約を合わせ、仕組みは Windows の流儀で |
| 上りの接続回数 | 2 回（scp ＋ land） | ステージングが数秒 700 でないことは受け入れる。3 回にする案は残しておく |
| macOS（zsh）からの上り | 対象外 | 手元で bash 版の pack がそのまま動くはずだが、BSD の tar や readlink の差を見ていない |

**実機で最初に確かめること**（机上では断定できない）

1. Windows の `tar.exe --version` に `bz2lib` と `liblzma` が出るか（tj / tx を上りで使えるか）
2. lf.exe（pwsh）で `cmd lfscp-ta !& $env:LFSCP_SELF pack ...` の形が動き、`$env:fx` が改行区切りで渡るか
3. lf にファイルのパスを渡すと、親で開いてカーソルが乗るか（Linux と Windows の両方）
4. `scp.exe -r <手元のフォルダ> host:/tmp/<まだ無い名前>` が、中身ごとその名前で作られるか（下りの逆向き）

## 実装で決めたこと

Dec 5, 2026 · 実装（449bc91〜3259843）で、この指示書から変えたこと・足したこと

| 項目 | 決めたこと | 理由 |
| --- | --- | --- |
| 上りの再試行 | 2 回目からは、試す前にリモートの半端なコピー先を `ssh rm -rf` で消す。消せなければ試すのをやめ、手元のかごを残す | `scp -r` は既にある先の中へ 1 段深く入れる（`/tmp/lfscp-…/out/…`）。この指示書の一般化では、リモートの先を「まだ無い」状態へ戻す手段が無かった |
| `Invoke-LfscpCopy` の成否 | `-Succeeded`（`[ref]`）で返す。判定は、手元ならフォルダがあること、リモートなら終了コードだけ | 値を返すと、式の中で呼ぶことになり、scp.exe の進み具合が端末に出なくなる |
| 下りの先を作る時期 | `ssh -t` が 0 で戻ってから作る。引数の段階では、同じ名前のファイルが無いことだけを見る | 空振り（q だけ、接続失敗）で空のフォルダを残さない。上りの先（land が最後に作る）とも揃う |
| 上りの一覧 | main.ps1 は見出し `== 送ったもの（N 件）：host:先` だけを出す。1 件ずつの行（上書きの印を含む）は land が出す | 同じ一覧を二重に出さない |
| zip | bsdtar に `--options zip:hdrcharset=UTF-8` を付ける | 付けないと名前が CP932 で書かれ、UTF-8 の印も立たないので、Linux の unzip で日本語名が化ける（バイト列で確認済み） |
| land の GC | land でも `__lfscp_gc` を回す | 上りしか使わないホストでは起動モードが動かず、取り残しを拾うものがいない |
| land の失敗時 | 本来の名前への rename に失敗したら、一時名をステージングへ戻す。先に同じ名前のフォルダがあれば、その 1 件を飛ばす（終了 1） | 一時名は唯一の写しなので消さない。フォルダへ mv するとその中へ入ってしまう |
| 1 文字のホスト | fzf で選んだ Host が 1 文字でも拒否する | 引数では弾けても、ssh の config から選べてしまう。scp.exe はそれをドライブと読む |
| `$env:fx` の区切り | session.windows.lfrc では `[char]10` と書く。lfscp.ps1 は、配列で渡された引数を 1 段平らにして受ける | 命令の文字列に `"` を入れず、lf が pwsh に渡すときの引用に左右されない |
| lfscp.ps1 の版 | `#Requires -Version 7.0` | lf のシェルは pwsh。main.ps1 は 5.1 でも動く |

**Windows の pack と bash 版の違い**（契約の外側）

- リンクは解かない（bash 版はフォルダのリンクを解く）
- 名前と元のパスの比べ方は、NTFS と同じく大文字小文字を区別しない
- bsdtar が Windows で作る tar には実行ビットが入らない

**実機で確かめたこと**

- `tar.exe --version`：bsdtar 3.8.9 に `bz2lib` と `liblzma` がある（上りでも tj / tx を使える）
- 下りと上りを実機で通し、問題なく動いた

**テスト**

- `test/lfscp/lfscp.ps1`（新規）：引数の判定、下りと上りの段取り（ssh.exe / scp.exe / lf を同じ名前の関数で偽物に差し替える）、Windows の pack の 7 形式・名前の規則・manifest。pwsh 7 と 5.1 の両方で通る
- `test/lfscp/lfscp.sh`：land と `-s` のテストを足した。WSL で動かしたときの失敗 4 件は、root で動かすので `chmod 000` が効かないことと、zip / unzip が無いことによる

**残したもの**

- 既存のバグ：bash 版の zip を python3 で作る退避路では、`-` で始まる名前が落ちる（`python3 -m zipfile -c` が `-dash` をオプションと読む）。zip / unzip が無いホストで再現する
- `%TEMP%` のパスに `'` が入っていると、lf に渡す `map go cd '…'` が壊れる（`'` を含むユーザー名は扱わない）
