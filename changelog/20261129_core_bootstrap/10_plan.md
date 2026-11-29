# core と bootstrap の見直し — 10 計画

Nov 29, 2026 · 前提は `00_analysis.md`（決定は §5 の D1〜D14）

## 1. できあがりの形

```
src/
  install.* / main.* / uninstall.*   entry（場所は今のまま。libs/bin を定義して作る。D12）
  core/                              番号なし = モジュールの木の外の library（D1）
    logger.{sh,zsh}                  log_info / log_warn
    facade.{sh,zsh,ps1}              facade + parse_args + rc ファイルの編集（sed_inplace / rc_block）
    detect.{sh,zsh}                  OS の種別・distribution・pm。副作用なし。macOS の pm は空（D10）
    installer.{sh,zsh,ps1}           github / cqi の取得、展開・配置、前提の解決（__rayrc_require、P8）
  00_bootstrap/                      ← 00_bin（group。D12）
    install.* / main.*               group delegate
    00_path/main.{sh,zsh,ps1}        libs/bin を PATH の先頭に足す（C1）
    00_prereq/install.{sh,zsh}       git curl grep tar gzip unzip（D8）
    00_prereq/install.ps1            Scoop 本体（D6）
    10_mise/                         ← 02_net/00_mise
  06_filesearch/10_stu/              ← 02_net/10_stu（D13）
  （02_net は無くなる）

libs/bin                             変わらない（モジュール名と切り離す）
libs/bootstrap/mise                  ← libs/net/mise
libs/filesearch/stu                  ← libs/net/stu
```

## 2. 既定にしたもの（ユーザーが明示していない点。違えば指摘してほしい）

| ID | 対象 | 既定 | 理由 |
|----|------|------|------|
| E1 | ps1 の helper の行き先 | `facade.ps1`: list_modules / module_enter / leave / error / **path_prepend**。`installer.ps1`: retry / run_installer / scoop_install / **link_dir / backup_item** | path_prepend は main で PATH を組み立てる側が使う。link_dir / backup_item は install のときに置くもの（claude / vim の junction）。ps1 には logger と detect の helper が無いので、そのファイルは作らない（I1 と同じ考え方） |
| E2 | main が読む core | **今と同じもの全部** | main は `__rayrc_github_downloader` をわざと残している（手で使えるように）。main で installer を読まなくすると、これが対話シェルから消える（振る舞いの変更） |
| E3 | fnm の unzip のチェック | 残す | 前提は bootstrap が入れる（D8）が、`--filter 20_nodejs` のときは bootstrap が走らない（D7）ので、ガードとしては要る |
| E4 | `/etc/os-release` の部分一致（analysis の P6） | この Epic では直さない | 実害が無い見込み |
| E5 | group delegate | facade を呼ぶだけ。処理はすべて子に置く | 他のグループと同じ形 |
| E6 | bootstrap の子の data dir | `libs/bootstrap/{path,prereq}` が空のまま作られるのを許す | `__rayrc_module_common_setup` が必ず作る。他の、data を持たないモジュールも同じ |
| E7 | stu の番号 | `06_filesearch/10_stu` | 他の単機能 CLI と同じ `1x`（互いに依存しない） |

## 3. フェーズ

コミットは I5 に沿って、移動（`refactor(move)`）、参照の書き換え（`refactor(ref)`）、振る舞いの変更（`fix:` / `feat(...)`）を分ける。各フェーズの終わりに受け入れ基準の結果を報告する。

| P | commit | 内容 | 受け入れ基準 |
|---|--------|------|-------------|
| **P0** | `refactor(move)` | `src/old.sh` を `test/old_args/old.sh` へ、`__rayrc_delegate_entry_test01` を `test/delegate_entry_test01/test01.sh` へ移す（D4） | `src/` から参照されていないこと（grep）。snapshot が変わらないこと |
| **P1** | `refactor(move)` | `common.{sh,zsh}` と `logger.{sh,zsh}` を `src/core/{logger,facade,detect,installer}.{sh,zsh}` に分ける。entry は今と同じ関数を読む（E2） | entry を source したあとの `declare -f`（`__rayrc_*` の全関数）が、分ける前と**バイト単位で一致**すること（bash / zsh）。Docker の install のログと snapshot（`.ci/snapshot.sh`）が一致すること |
| **P2** | `refactor(move)` | `common.ps1` を `src/core/{facade,installer}.ps1` に分ける（E1） | pwsh コンテナで、構文エラーが 0、定義される関数の本文が分ける前と一致、`load_order.sh --ext ps1` と実際の読み込み順が一致すること |
| **P3** | `refactor(ref)` | entry ごとの手書きの unset 一覧をやめる。core の各ファイルが「自分が定義した関数」を entry の配列に足し、entry の最後にその配列を unset する（残すものは名前で除く。`__rayrc_` の接頭辞でまとめて消すと、`__rayrc_fnm_cleanup` と `__rayrc_github_downloader` も消えてしまう）。group delegate のコメント（`src/common.ps1 を参照`、約 20 ファイル）と `.ci/mv_util.sh` の雛形を書き換える | install / main / uninstall のあとに残る `__rayrc_*` の関数と変数が、P1 の後と一致すること（bash / zsh / pwsh） |
| **P4** | `refactor(ref)` | `00_bin/main.sh` は `__rayrc_bin_dir` を自分で組み立てず（`${__rayrc_package:3}` を使わず）、entry の値を使う。`00_bin/main.ps1` の `New-Item` を `src/main.ps1` に移す（ps1 の main は entry で libs/bin を作っていない） | snapshot が一致すること（値は同じ） |
| **P5** | `refactor(move)` | `git mv src/00_bin src/00_bootstrap`（**mv_util は使わない**。libs/bin まで動いてしまう）。group にして、delegate（sh / zsh / ps1）と `00_path`（main）・`00_prereq`（install）に分ける（E5） | `load_order.sh`（3 方言）で `bootstrap/path` と `bootstrap/prereq` がいちばん先に並ぶこと。`libs/bin` の中身と PATH が変わらないこと。ログの違いが、group の行が 1 つ増えて字下げされることだけであること |
| **P6** | `refactor(move)` → `refactor(ref)` | mv_util で `02_net/00_mise` を `00_bootstrap/10_mise` へ、`02_net/10_stu` を `06_filesearch/10_stu` へ移し、`02_net` の delegate を消す。そのあと、mise の中の「02_net は暫定」というコメントを直す | snapshot の差分が `MISE_*` と stu の設定のパス（`libs/net/...` から新しい場所へ）だけであること。`load_order.sh` に `net` が無いこと。`git ls-files libs/net` が空であること |
| **P7** | `fix(detect)` | OS 判定から brew の install を取り除き、macOS の pm を空にする（D10） | OS を macOS に見せかけて判定し、ネットワークに出ないこと（`curl` を stub して、呼ばれないことを見る）、pm が空になること |
| **P8** | `feat(installer)` | `src/core/installer.{sh,zsh}` に `__rayrc_require <cmd>[=<pkg>]...` を作る。<br>・あれば何もしない。<br>・pm ごとの書式で入れる（apt-get・dnf・yum・tdnf: `install -y`、apk: `add --no-cache`、pacman: `-S --needed --noconfirm`、opkg: `install`）。repo の更新は、実際に入れるときに 1 回だけ行う。<br>・root なら直接実行する。root でなければ、`sudo -n true` が通るときだけ sudo を使う（D2）。<br>・入れられなければ、足りないものと実行すべきコマンドを表示して `return 8`。macOS は pm が空なので、案内だけを出す（git なら `xcode-select --install`）。<br>photon の pm の文字列から `sudo` を外す。`00_prereq/install.{sh,zsh}` を `__rayrc_require git curl grep tar gzip unzip` に置き換える（D8） | Docker で次を確かめる。<br>(1) `python:3.13`: pm を 1 回も呼ばず、snapshot が P7 の後と一致する。<br>(2) `debian:bookworm-slim`（root）: 足りないものが入り、install 全体が通る。<br>(3) 同じイメージで root でないユーザー（sudo 無し）: 警告 1 つに `sudo apt-get install -y ...` が出て、prereq だけが失敗し、後続のモジュールは走る。<br>(4) NOPASSWD の sudo を持つユーザー: 入る。<br>(5) `amazonlinux:2023` / `archlinux`（root）: dnf / pacman の書式で入る。<br>(6) どの場合も、2 回目は pm を呼ばない（冪等） |
| **P9** | `docs` | CLAUDE.md: `src/core/`、I6、`--filter` は 2 回目以降の用途であること（D7）。`bash.md`: 番号の表（`00_` = bootstrap の group、`02_` は空き）、C1 を `00_bootstrap/00_path` にする、C6（`00_prereq` < `10_mise`。mise の installer は curl を使う。①）、関数の一覧とその場所、`__rayrc_require`。あわせてこの Epic の進捗を書く | — |

P1〜P6 では振る舞いを変えない（P6 で変わるのはパスだけ）。振る舞いを変えるのは P7 と P8。

## 4. 進捗

| P | 状態 | 結果 |
|---|------|------|
| P0 | 済 | `src/` から参照が無い（grep）。消した関数は定義した直後に unset されていたので、実行時の状態は変わらない（inferred） |
| P1 | 済 | verified: `declare -f`（bash、380 行）/ `functions`（zsh、369 行）が分ける前とバイト単位で一致。Docker の install のログと snapshot が bash / zsh とも一致（追跡ファイルだけを書き出した木どうしで比べた。下の「検証で分かったこと」の 1）。`load_order.sh` の一致は、最初は引数（`--root` / `--phase`）を付け忘れて usage どうしを比べていた。P5 の前に比べ直して、3 方言 × 2 phase とも基準と一致した |
| P2 | 済 | verified（pwsh 7 / Linux コンテナ）: 全 `.ps1` の構文エラーが 0。関数の本文が分ける前と一致（137 行）。同じ libs の上で `src/main.ps1` を読んだあとの関数・alias・env・残る変数が一致 |
| P3 | 済 | verified: install / main / uninstall のあとに残る `__rayrc_*` の関数と変数が、bash / zsh とも P1 と一致（zsh の unset の警告も出ない）。snapshot と install のログも基準と一致 |
| P4 | 済 | verified: P5 と合わせて確かめた（P5 の欄） |
| P5 | 済 | verified: snapshot（bash / zsh）は基準と一致。install のログの違いは `bin` の行が `bootstrap` と、字下げされた `prereq` になったことだけ。ps1 の main を読んだあとの状態（PATH を含む）が P3 と一致。`load_order.sh` の違いは先頭の 1 行が group + 子の 2 行になったことだけ |
| P6 | 済 | verified: snapshot の差分は `MISE_*` と `STU_ROOT_DIR` のパスだけ。install のログは `net` の行が消え、stu が filesearch の中に移っただけ。`git ls-files libs/net` は空 |
| P7 | 済 | verified: `OSTYPE=darwin` に見せかけた判定（bash / zsh）で `curl` が呼ばれず、pm が空。git が無いと `xcode-select --install` を案内して 8 を返す。直す前のコードでは Homebrew の installer を `curl` で取りに行くことを再現した。**Mac 実機は untested** |
| P8 | 済 | verified（コンテナ）: 下の表。どのケースも 2 回目は pm を呼ばない（冪等）。`debian:bookworm-slim`（root）で install の全体が警告なしで通り、fnm を含む全ツールが入った。python:3.13 の snapshot と install のログは P6 と一致 |
| P9 | 済 | CLAUDE.md（I9、`--filter` の注意、prereq と brew、snapshot の比べ方）、`bash.md`（番号の表、関数の一覧と場所、`__rayrc_core_fns`、C1 / C6、mv_util の注意） |

### P8 のケース

| イメージ / ユーザー | 1 回目 | 2 回目 |
|-------------------|-------|-------|
| python:3.13 / root | pm を呼ばない。表示も無い | 同じ |
| debian:bookworm-slim / root | `apt-get update -y` → `apt-get install -y git curl unzip` | pm を呼ばない |
| debian-slim / NOPASSWD の sudo | `sudo` を付けて入れた | 何もしない |
| debian-slim / sudo にパスワードが要る | `sudo -n` が通らないので、`sudo apt-get ...` のコマンドを表示して 8 | 同じ表示 |
| debian-slim / sudo 無し | 同上 | 同じ表示 |
| debian-slim / root / apt が失敗（:80 がふさがれた） | pm を呼び、入らなかったのでコマンドを表示して 8 | やり直して同じ表示 |
| amazonlinux:2023 / root | `yum makecache` → `yum install -y git tar gzip unzip` | pm を呼ばない |
| archlinux / root | `pacman -Sy --noconfirm` → `pacman -S --needed --noconfirm git unzip` | pm を呼ばない |
| zsh / debian-slim / root | 入れた | 何もしない |

## 5. 追加（2026-11-29、P9 のあと）

| # | commit | 内容 | 結果 |
|---|--------|------|------|
| A1 | `fix:` | `install` / `uninstall` の shell の判定を `ps` から `$ZSH_VERSION` / `$BASH_VERSION` に変える（下の 2） | verified: `ps` の無い debian-slim で bash / zsh の install と uninstall が通る。`sh`（dash）は今までどおり未対応。python:3.13 の snapshot は不変 |
| A2 | `refactor(move)` | `09_terminal` → `18_gui`、`05_editor/10_vscode` → `18_gui/10_vscode`。空になった `05_editor` を消す（GUI アプリの設定を `libs/gui/` に集める。niri は `70_niri` のまま） | verified: ps1 の install の並びだけが変わる |
| A3 | `fix(python)` | httpie の「入れ済み」の判定を、他の 4 つと同じ「コマンドが実行できるか」にそろえる（venv があってもリンクが切れていれば入れ直す。11/28 より前の単体の `http` からの入れ替えはやめる）。uv tool の 5 つすべてで、失敗したら警告して `return 8`（ps1 は警告だけ） | verified: 失敗する偽の uv で 5 つとも警告が出る |
| A4 | `fix:` | bash の main / uninstall で `__rayrc_install_filter` を local にする（下の 3） | verified: main のあとに残る `__rayrc_*` の変数が 0 |
| A5 | `test(ci)` | `.ci/snapshot.sh` は、git が扱うファイル（追跡 + ignore されていない新しいもの）だけをコンテナに渡す（下の 1） | 下の snapshot |
| A6 | `feat(iterm2)` | `18_gui/10_iterm2/install.zsh`（macOS、iTerm2 があるときだけ）。設定の読み込み先を `libs/gui/iterm2/config` にし、変更は自動で保存させる（`PrefsCustomFolder` / `LoadPrefsFromCustomFolder` / `NoSyncNeverRemindPrefsChangesLostForFile(_selection)=2`。キーは iTerm2 のソースで確かめた）。切り替える前の設定は `defaults export` で `~/.local/rayrc/backup/gui/iterm2/` に退避する。退避先は core の `__rayrc_backup_dir`（今後ほかの退避もここに寄せる） | verified（偽の `defaults`、Linux の zsh）: 1 回目に退避 + 4 つのキー、2 回目は何もしない、iTerm2 を起動したことが無ければ退避しない、macOS 以外は何もしない。**Mac 実機は untested** |

### 検証で分かったこと（1・2・3 は 5 の追加で直した）

1. `.ci/snapshot.sh` は作業ツリーを ignored な `libs/` ごとコンテナにコピーする。このホストの `libs/bin/http` は `/home/ray/.rayrc/...` への絶対パスの symlink なので、コンテナ（`/root/.rayrc`）ではリンク切れになり、`HTTPIE_CONFIG_DIR` が出ないなどの違いが出た。比べるときは、追跡ファイルだけを書き出した木で snapshot を取る（CLAUDE.md に書いた）
2. **トップの `install` は `ps` に依存している**（`ps -o args= -p $$` で shell を判定する）。`debian:bookworm-slim` と `amazonlinux:2023` のコンテナには `ps` が無く、「not supported SHELL」で何も始まらない（verified）。bootstrap より手前なので、00_prereq では救えない。`$BASH_VERSION` / `$ZSH_VERSION` で判定すれば `ps` は要らない（inferred）
3. bash の main を読むと `__rayrc_install_filter` が対話シェルに残る（zsh の main は local 宣言しているので残らない）
4. httpie の install は `uv tool install` の出力を捨て、失敗しても警告を出さない
5. alpine 用の「毎回 `apk add tar`」はやめた（busybox の tar で足りる見込み。inferred、untested）。alpine には bash が無いので、bash の install はそもそも走らない
