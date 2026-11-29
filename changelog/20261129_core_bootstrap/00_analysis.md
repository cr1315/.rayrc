# core と bootstrap の見直し — 00 分析

Nov 29, 2026

> 原文（ユーザー、要約）: 00_bin を見直したい。unzip のような前提ツールのチェックをしていない。全 shell が同じツールを要るわけではないので、shell ごとに必要なものをチェック・インストールしたい。今はパッケージマネージャーに任せているが、そこも考え直したい。昨日入れた mise を 02_net に置いたのも見直したい。`src/` に 00_core（または 00_arch）を作り、common をそこへ移し、機能ごと（download / install / argparse / detection）にファイルを分けて、install / main から source する。テスト用の関数は test へ移すか消す。`src/old.sh` は要らなければ消す。

**スコープ**: (A) `common.{sh,zsh,ps1}` の機能ごとの分割と置き場所、(B) 前提ツール（prerequisite）の扱い（00_bin）、(C) mise の置き場所、(D) 不要コードの整理（`old.sh`、テスト用関数）。

確度の表記: **verified**（実行して確認） / **inferred**（コードを読んだうえでの推論） / **untested**（未検証）

---

## 0. 結論

1. **前提ツールのチェックは、`--filter` を付けると一度も走らない**（inferred: facade はトップレベルでも filter のトークンを 1 つ消費する。`--filter text,bat` の `text` は `00_bin` に一致しないので、`00_bin/install.sh` は飛ばされる）。前提の解決は「モジュールの 1 つ」ではなく、core の機能として、使う側から呼ぶ形にするべき（§2.3）。
2. **今の `${pm} install -y <pkg>` は、apt / yum / dnf / tdnf でしか成り立たない**。apk と pacman では失敗する（verified: どちらも rc=1）。brew / opkg も `-y` を受け付けない（inferred）。root でない場合は sudo を付けず、出力を捨てているので、**黙って失敗する**（inferred。photon だけ pm の文字列に `sudo` が入っている）。
3. **macOS では、OS 判定（`__rayrc_determine_os_type`）の中で Homebrew を入れている**。この関数は `main.{sh,zsh}` と `uninstall` からも呼ばれるので、brew の無い Mac では、新しいシェルを開くたびに brew の installer が走る（inferred。Mac では未実行）。CLAUDE.md の「brew はモジュールが言うところだけ」とも食い違う。判定は副作用を持たないようにする。
4. **unzip を要るのは今、sh / zsh の fnm だけ**（公式 installer が自分で unzip する。verified: grep）。yazi も使うが `disabled`。`__rayrc_install_binary` の `.zip` 分岐を通る sh / zsh のモジュールは今は無い。PowerShell は Scoop が展開するので要らない。→ 「shell ごとに必要なものが違う」のはそのとおりで、さらに**モジュールごと・filter ごと**にも違う。中央のリスト（00_bin）より、使う側が宣言する形のほうが合う（§2.3）。
5. **Docker のテストは、前提ツールの経路を一度も通していない**。ベースの `python:3.13` には git / curl / tar / unzip / xz / bzip2 が全部入っている（verified）。`debian:bookworm-slim` には git / curl / unzip / xz が無く、`amazonlinux:2023` には tar / gzip / git / unzip が無い（verified）。
6. `common.sh` の関数は、ユーザーの挙げた 4 種類（download / install / argparse / detection）のほかに、**facade（モジュール機構そのもの）**と **rc ファイルの編集**（`__rayrc_sed_inplace` / `__rayrc_rc_block`）がある。分割は 7 ファイル程度になる（§1.2）。
7. 置き場所の名前に `00_` を付けると、I1（ディレクトリ = モジュール）と I2（`libs/core` への写像）と I4（ordinal で読まれる）を名乗ることになるが、core はどれにも当たらない（entry が最初に source するもので、facade に読まれるモジュールではない）。**`src/core/`（番号なし）を推す**（§1.3）。`arch` は CPU アーキテクチャ（`uname -m`）と Arch Linux（`70_niri/70_arch`）の両方とぶつかるので避けたい。
8. mise の置き場所は、**mise を何として使うか**で決まる。今は本体と env だけで、使っている側が無い（§3）。

---

## 1. (A) common の分割

### 1.1 今の中身（verified: `src/common.sh` を読んだ。zsh は検出の警告文が 1 行違うだけで、同じ並び）

| 関数 | 分類 | 誰が使うか |
|------|------|-----------|
| `__rayrc_github_downloader` | download | sh / zsh の各 install（install 後も、手で使えるようにわざと残している） |
| `__rayrc_cqi_downloader` | download | eza / navi（macOS） |
| `__rayrc_install_binary` / `__rayrc_place_binary` | 展開・配置 | sh / zsh の各 install |
| `__rayrc_sed_inplace` / `__rayrc_rc_block` | rc ファイルの編集 | install / uninstall の entry |
| `__rayrc_module_common_setup` | facade | 全モジュール |
| `__rayrc_list_modules` / `__rayrc_source_facade` | facade | entry、group delegate、`--fzf` |
| `__rayrc_parse_args` | argparse | install の entry だけ |
| `__rayrc_determine_os_type` / `__rayrc_determin_os_distribution` | detection | 3 つの entry（main も） |
| `__rayrc_delegate_entry_test01` | テスト | **誰も呼ばない**。定義の直後に unset している。中で呼ぶ `__rayrc_global_vars` はどこにも定義が無い |
| （`logger.sh`）`__rayrc_log_info` / `__rayrc_log_warn` | log | 全部 |

PowerShell（`src/common.ps1`）は中身が違う: facade（`__rayrc_list_modules` / `__rayrc_module_enter` / `leave` / `error`）、`__rayrc_path_prepend`、`__rayrc_retry`、`__rayrc_scoop_install`、`__rayrc_run_installer`、`__rayrc_link_dir` / `__rayrc_backup_item`。

### 1.2 分割案（変更理由ごと）

> D9 で 4 種類（facade / installer / logger / detect）に改めた。下の表は最初の案として残す。

| ファイル（`.sh` / `.zsh` / `.ps1`、I6） | 中身 | 変わる理由 |
|----------------------------------------|------|-----------|
| `log` | logger（今の `logger.{sh,zsh}` を移す） | 出力の形 |
| `facade` | `module_common_setup` / `list_modules` / `source_facade`（ps1: enter / leave / error） | モジュール機構の意味論（I8） |
| `args` | `parse_args` | install のオプション |
| `detect` | OS 種別・distribution・pm の facts。**副作用なし**（brew を入れない） | 対応 OS の追加 |
| `pkg`（新規） | 前提ツールの解決（§2.3）。ps1 では Scoop の bootstrap と `__rayrc_scoop_install` | pm ごとの書式、権限の扱い |
| `fetch` | `github_downloader` / `cqi_downloader`（ps1: `retry` / `run_installer`） | 取得元（GitHub の HTML、cqi の tag） |
| `place` | `install_binary` / `place_binary` | 展開形式・配置の仕方 |
| `rcfile` | `sed_inplace` / `rc_block`（ps1: `link_dir` / `backup_item` は退避なので別にするか要検討） | rc の managed block の形 |

ユーザーの挙げた「download / install 系」を `fetch` と `place` に分けたのは、取得元が変わる理由（GitHub の仕様変更、mise への置き換え）と、展開・配置が変わる理由（新しいアーカイブ形式）が別だから。1 つにまとめても大きな害は無いので、ここは好みで決めてよい。

**分割で得られるもの**（inferred）:
- entry ごとに要るものだけを読める。`main` は `log` + `facade`（+ `detect` を残すなら `detect`）だけでよく、シェルの起動ごとに download / 展開 / argparse の関数を定義しては消す、をやめられる。
- 今は `install.sh` / `main.sh` / `uninstall.sh`（zsh も）が、それぞれ手で unset の一覧を持っていて、ずれやすい。core の各ファイルが「自分の定義した関数」を entry の配列に足し、entry の最後にその配列だけを unset する形にできる。
  - `__rayrc_` の接頭辞でまとめて unset するのは**だめ**。`10_fnm/main.zsh` の `__rayrc_fnm_cleanup`（zshexit の hook）と、わざと残している `__rayrc_github_downloader` が消える（verified: main の中で定義され、unset されない関数を grep した）。

**分割しても変わらないもの**: `install_binary` / `cqi_downloader` などは sh と zsh で同じ本文を持っている（I1 / I6 があるので、1 つのファイルを共有はしない）。分けたあとは、ファイル単位で diff を取れば同じかどうかを CI で確かめられる（今は関数を目で突き合わせている）。

### 1.3 置き場所

| 案 | 意味 | 問題 |
|----|------|------|
| **`src/core/`（推す）** | 番号が無い = モジュールの木の外。entry が最初に source する library | 無し。facade は `<phase>.sh` の無いディレクトリを列挙しないので、読み込み順にも `--fzf` の候補にも出ない（inferred: `__rayrc_list_modules`） |
| `src/00_core/` | 原文の案 | `00_` は I1 / I2 / I4 を名乗る。`libs/core` があるように見え、`load_order.sh` を読む人には「phase の無いモジュール」に見える。ファイル名に `install.sh` / `main.sh` を使えなくなる（facade が拾う） |
| `src/00_arch/` | 原文の案 | 上と同じ。加えて `arch` が `uname -m` と Arch Linux とぶつかる |

entry（`src/install.sh` など）は今の場所のまま。I1 / I6 / `bash.md` の記述は、core を足す形で書き換える。

---

## 2. (B) 前提ツール（00_bin）

### 2.1 今の動き（verified: `src/00_bin/install.{sh,zsh}` を読んだ）

- git / curl / grep / tar のどれかが無ければ repo を更新し、無いものを `${pm} install -y` で入れる。出力はすべて捨てる。
- apk のときは、`apk add tar` を毎回実行する（無条件）。
- unzip はコメントアウトされている。
- zsh だけ、pm が空のときに止まる guard がある（`${=empty} >&/dev/null` が `$NULLCMD` で止まるため）。

### 2.2 問題

| # | 問題 | 確度 |
|---|------|------|
| P1 | `--filter` を付けると 00_bin が飛ばされ、前提が一度もチェックされない | inferred（facade のコード）。確かめ方: 空の `debian:bookworm-slim` で `source ./install --filter text,bat` |
| P2 | `install -y` は apk / pacman で失敗する。brew / opkg も `-y` を受け付けない | verified（apk / pacman）/ inferred（brew / opkg） |
| P3 | root でないとき、sudo を付けずに実行し、出力を捨てるので黙って失敗する | inferred |
| P4 | gzip を見ていない。`amazonlinux:2023` のコンテナは tar も gzip も無い（EC2 の AMI には入っている見込み）。tar だけ入れても `.tar.gz` は展開できない | verified（コンテナ）/ inferred（AMI） |
| P5 | macOS の git は `/usr/bin/git` の shim で、Command Line Tools が無いと、`command -v git` は通るのに実行すると CLT の installer を出して失敗する。macOS の eza / navi（`cqi_downloader` が `git ls-remote` を使う）がここに当たる | inferred |
| P6 | 判定が `/etc/os-release` の部分一致で、並び順に依存する。CentOS / Rocky / Alma は `ID_LIKE` に `rhel` を持つので rhel の分岐に入り、centos の分岐（dnf）には来ない（yum が dnf の別名なので実害は無い見込み） | inferred |
| P7 | macOS の判定が brew を入れる（§0 の 3）。main でも走る | inferred |
| P8 | main（シェルの起動ごと）が判定のために `grep` を最大 11 回 fork する。facts を main で使うのは `22_glances/main.sh`（Synology の判定）だけ | inferred |

### 2.3 設計案: 使う側が宣言し、core がまとめて解決する

**宣言**: 前提ツールを使う場所で `__rayrc_require <cmd>...` を呼ぶ。
- core 自身: `fetch` → curl、`place` → tar / gzip（`.zip` のときだけ unzip）、`cqi_downloader` → git
- モジュール: `10_fnm/install.{sh,zsh}` → unzip（今の手書きのチェックを置き換える）、`10_viewer/20_git` → git、fnm / claude の zsh 版 → bash（installer を bash に pipe している）

こうすると、**dialect ごと・モジュールごと・filter ごと**に、実際に要るものだけが解決される。00_bin が全員の都合を知っている必要も無くなる（00_bin の install は不要になり、00_bin は PATH の main だけになる。C1 は残る）。

**解決の順**（`pkg`）:
1. ある → 何もしない（ほとんどの実行はここで終わる。fork は `command -v` だけ）
2. pm で入れる。pm ごとの書式を表で持つ（apt-get / dnf / yum / tdnf: `install -y`、apk: `add --no-cache`、pacman: `-S --needed --noconfirm`、opkg: `install`、brew: `install`（root では実行しない））。repo の更新は、実際に入れる必要があるときに、1 回の install につき 1 回だけ行う。コマンド名とパッケージ名が違うもの（例: apt の `xz` → `xz-utils`）だけを表に持つ
3. 権限: root なら直接。root でなければ sudo を使う（**どこまで使うかは要決定**: Q2）
4. 入れられないとき: 実行すべきコマンドをそのまま表示し、`return 8`（そのモジュールだけが失敗し、後続は走る）

**fail fast**: core 自身が要るもの（curl / tar / gzip）は、entry の最初に 1 回 `__rayrc_require` する。これが無いと 30 個のモジュールが同じ理由で 1 つずつ失敗するので、最初に 1 つのはっきりした警告で止める。

**PowerShell**: 00_bin の `install.ps1`（Scoop 本体の bootstrap）は、同じ考え方で `pkg.ps1` に移せる（`__rayrc_scoop_install` が最初に呼ばれたときに Scoop を入れる）。これで `-Filter` のときも Scoop が入る。

### 2.4 dialect ごとの前提（inferred: grep。§2.3 の宣言を入れるときに確定する）

| ツール | sh（Linux） | zsh（macOS） | ps1（Windows） |
|--------|-----------|-------------|---------------|
| curl / tar / gzip | 要る（core） | 要る（OS 標準） | 要らない（Scoop / `irm`） |
| git | eza / navi の macOS 分岐、gitstatus | 同左（P5 に注意） | gitstatus の設定。Scoop の bucket の追加（要確認） |
| unzip | fnm | fnm | 要らない |
| bash | （自分自身） | fnm / claude の installer | 要らない |
| Scoop | — | — | 要る |

---

## 3. (C) mise

今（verified: `src/02_net/00_mise/`）: sh / zsh は公式 installer で `libs/bin/mise`、ps1 は Scoop。main は `MISE_*` を `libs/net/mise/*` に向けるだけ。activate / shims は無し。mise を呼んでいるモジュールは無い（前の Epic で eza / navi は cqi に切り替えた）。`bash.md` にも「02_net は暫定」とある。

置き場所は役割で決まる:

| 役割 | 置き場所 | 中身 |
|------|---------|------|
| M1. ユーザーが使う version manager（fnm / uv の仲間） | ツールのグループ（どこにするかは要決定） | 今のまま |
| M2. rayrc の取得 backend（`github_downloader` と各モジュールの `case "${os}-${arch}"` を `mise install-into` などに置き換える） | **本体の取得は core の前提**（`__rayrc_require mise` を `fetch` から呼ぶ。filter に関係なく入る）。ユーザー向けの env（`MISE_*`）は main を持つモジュールとして残す | 本体の取得と env を分ける |

M2 の得失（前の Epic `20261128_install_fzf` の §3 で確かめたもの）:
- 得: aqua backend は checksum を確かめる。各モジュールの os / arch の分岐（sh / zsh で約 30 ファイル）がほぼ要らなくなる
- 失: 版の一覧を GitHub API で取るので、認証なしは 60 回 / 時の rate limit に当たる（今の HTML scraping は当たらない）。vfox plugin は `install-into` の前に `mise install` が要る。Linux の eza で mise は gnu 版を選んだ（rayrc は古い glibc のために musl を選んでいる）。navi は darwin 版の欠けた版がある

M2 は大きな変更なので、**この Epic では置き場所の決定と、M2 を選ぶなら別 Epic に切り出すところまで**にしたい。

---

## 4. (D) 不要コードの整理

| 対象 | 今 | 案 |
|------|----|----|
| `src/old.sh` | どこからも読まれていない（verified: grep。`20261118_unify_module_tree` の T9 に「整理する」とある） | 削除（git の履歴に残る） |
| `__rayrc_delegate_entry_test01`（`common.sh`） | 呼ばれず、中で呼ぶ関数も無い（verified） | 削除。`test/` に移しても動かないものを残すだけになる |
| `test/` の他のもの（`common_setup_in_parent` など） | 今回は触らない | 別途 |

---

## 5. 決定

| ID | 論点 | 決定 |
|----|------|------|
| D1（Q1） | core の置き場所 | **`src/core/`**（番号なし。モジュールの木の外） |
| D2（Q2） | 前提が無く root でないとき | **`sudo -n` だけ使う**（パスワード無しの sudo が通るときだけ自分で入れる）。だめなら、何が足りないかと、実行すべきコマンドをそのまま表示し、ユーザーに入れてもらう（そのモジュールは `return 8`） |
| D3（Q3） | mise の役割 | **M1: ユーザーが使う version manager**（fnm / uv の仲間）。取得 backend にはしない |
| D4（Q4） | `old.sh` とテスト用関数 | **`test/` へ移す**（バックアップとして） |
| ~~D5~~ | ~~mise は `02_net` のまま~~ | D12 で置き換え |
| D6（Q5） | ps1 の分割 | **`common.ps1` も `src/core/` に分ける**。Scoop の bootstrap は core に移さず、installer の前提の準備として bootstrap モジュールに置いたままにする（D12 で `00_bootstrap/00_prereq/install.ps1`） |
| D7 | `--filter` で bootstrap が飛ばされる件（P1） | **今のまま。文書化する**（`--filter` は 2 回目以降の用途。最初の install は全体で行う） |
| D8 | モジュール固有の前提（unzip など）の宣言場所 | **bootstrap にまとめる**（`00_prereq/install.{sh,zsh}` のリストに unzip と gzip を足す。ps1 には足さない）。前提が 1 か所で見え、dialect ごとの違いは各 dialect のファイルが表す。§2.3 の「使う側が宣言する」案は採らない。解決の仕組み（pm ごとの書式、`sudo -n`、失敗時のメッセージ）は core に置く |
| D9 | core の分け方 | **4 種類**（2026-11-29 に改めた。細かく分けすぎない）: `facade`（facade + args + rc ファイルの編集）、`installer`（download + 展開・配置 + pm での前提の解決。「download」という名前はやめる）、`logger`、`detect` |
| D10 | macOS の pm | **brew も zerobrew も使わない**。OS 判定で brew を入れるのをやめ、macOS の pm は空にする。今の取得経路（GitHub release、eza / navi は cargo-quickinstall）は brew を使わない（verified: grep で brew を呼ぶ箇所はコメントだけ）。前提が足りないときは、入れ方を案内する（git なら `xcode-select --install`）。zerobrew は見送り（§6）。ユーザーが別に調べて、また入れるかもしれない |
| D11（Q7） | main で OS 判定を走らせるか | **今のまま走らせる**（brew を入れる副作用は D10 で取り除く） |
| D12 | 00_bin | **`00_bootstrap` に改名し、group にする**。モジュール名と `libs/bin` を切り離す（`bin` は 1 つの記号にすぎず、名前を重ねたせいで子を持てなかった）。構成は `00_path`（main: `libs/bin` を PATH の先頭に足す。C1）/ `00_prereq`（install: sh・zsh は前提ツール、ps1 は Scoop 本体）/ `10_mise`（`02_net/00_mise` から移す）。`libs/bin` は**今のまま entry が作る**（`--filter` で bootstrap が飛ばされても壊れない） |
| D13 | stu | **`06_filesearch/10_stu` に移す**（いずれ AWS のサブモジュールにするかもしれない）。これで `02_net` は無くなる |
| D14 | 既存ホストの実行時データ | **移行しない**。git pull したホストでは、追跡されていない `libs/net/mise/*` と `libs/net/stu/config/error.log` が古い場所に残る。手で消す |

### D8 / D10 / D12 に伴う注意

- 00_bin の改名に `.ci/mv_util.sh` は使えない。mv_util は data plane も一緒に動かすので、`libs/bin` が `libs/bootstrap` に移ってしまう（inferred: data plane を残すオプションが無い）。改名は `git mv` で control plane だけを動かす。mise と stu の移動には mv_util を使う。
- `libs/bin` を作っているのは、今も 00_bin ではなく entry（install / main / uninstall、3 方言）（verified: grep）。00_bin の名前に結びついていたのは、`00_bin/main.sh` の `__rayrc_bin_dir="${__rayrc_libs_dir}/${__rayrc_package:3}"` の 1 行だけ。
- `--filter bin` は `--filter bootstrap` になる。
- macOS では前提を自分で入れる手段が無くなる。macOS は curl / tar / gzip / unzip を標準で持つので、足りなくなるのは実際には git くらい（inferred）。
- §2.3 は D8 で採らないことになった（設計の比較として残す）。

## 6. zerobrew の調査（見送り。将来の参考として残す）

**結論（2026-11-29）: 入れない**（D10）。prebuilt が取れないと Rust のビルドに落ちること、macOS では `/opt/zerobrew` に固定されていること、Homebrew の bottle の仕組み自体をまだ評価できていないことが理由。

### 6.1 installer を読んだ結果（verified: `https://zerobrew.rs/install` を落として読んだ。実行はしていない）

| 項目 | 内容 | rayrc への影響 |
|------|------|---------------|
| 何か | Homebrew の bottle を入れる Rust 製の client。content-addressed store から link する。README は "Experimental"、Homebrew と併用を推している | — |
| バイナリ | `zb` / `zbx`（/ `zb-brew`）。release asset は生のバイナリ（`zb-darwin-arm64` など、`releases/latest/download/`） | `ZEROBREW_BIN` で `libs/bin` に置ける |
| rc の書き換え | installer の最後の `zb init` が書き換える。`--no-modify-path` で止まる | 必ず `--no-modify-path` を付ける |
| prefix | macOS では `ZEROBREW_ROOT=/opt/zerobrew` に固定（env では変えられない。`ZEROBREW_PREFIX` だけ env で変えられる）。Linux は `~/.local/share/zerobrew` | data plane（`libs/`）に閉じ込められない見込み。`/opt` の作成に管理者権限が要る |
| 権限 | root で実行すると拒否する。「必要なら installer が自分で権限を求める」 | D2（`sudo -n` だけ）とぶつかる。Mac で `sudo -n` が通らなければ、`/opt/zerobrew` を作るコマンドを案内して止めることになる（inferred: `zb init` が sudo を使う、とは installer から読める範囲の推論） |
| 失敗時の fallback | prebuilt の取得に失敗すると、**rustup で Rust を入れ、`~/.zerobrew` に clone して source build する** | ホストを大きく変える。installer を pipe する方式（取得方法の 1 番）だと止められないので、**release のバイナリを直接取り（2 番）、`zb init --no-modify-path` を自分で呼ぶ**方式を推す |
| 前提 | curl / git / mkdir / cp / chmod / uname | git は 00_bin と同じ問題（上の注意） |

### 6.2 Mac での事前確認（ユーザーが実行。2026-11-29、zsh）

zb のバイナリを `/tmp` に落として、help を見ただけ。`zb init` は実行していない。

```
zb 0.4.2
Usage: zb init [OPTIONS]
      --no-modify-path  Do not modify shell configuration files
      --auto-init       Automatically initialize data directories without prompting or modifying shell configuration [env: ZEROBREW_AUTO_INIT=]
  -v, --verbose... / -q, --quiet / -h, --help
Usage: zb install [OPTIONS] <FORMULAS>...
      --no-link            Do not create symlinks after installation
  -s, --build-from-source  Build from source instead of using bottles
      --auto-init          (同上) [env: ZEROBREW_AUTO_INIT=]
  -v, --verbose... / -q, --quiet / -h, --help
sudo -n: 0                                   ← sudo -k の直後でも通った（このユーザーの Mac は NOPASSWD の見込み。D2 の sudo -n が通る）
ls: /opt/zerobrew: No such file or directory
```

分かったこと: `zb install` に `-y` は無く、確認なしで入れるには `--auto-init`（または `ZEROBREW_AUTO_INIT`）を使う。`--quiet` がある。

### 6.3 まだ分かっていないこと（また入れるときに確かめる）

- `zb init` が `/opt/zerobrew` を作るときに sudo を使うか。使うなら `sudo -n` で通るか
- `ZEROBREW_PREFIX` を `libs/` に向けたときに bottle が動くか（Mach-O の relocation の制約）
- `zb install` の終了コード（入っているとき、formula が無いとき）
