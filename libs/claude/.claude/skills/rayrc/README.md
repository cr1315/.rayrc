# rayrc — Claude Code plugin

rayrc が管理する Claude Code 向けツール一式。`~/.claude/skills/rayrc/` に置くだけで
`rayrc@skills-dir` として読み込まれる（in place、cache へのコピーなし、install 不要）。

## 構成

| パス | 役割 | 変わる理由 |
|---|---|---|
| `.claude-plugin/plugin.json` | manifest（名前・`defaultEnabled`） | plugin のメタ情報 |
| `hooks/hooks.json` | hook の登録（どの event で何を呼ぶか） | 介入点の追加・変更 |
| `scripts/compact-guard` | 圧縮の先送り・transcript 退避・増分記録 | 仕組み |
| `prompts/compact-directives.md` | 圧縮時の要約指示 | 要約の質のチューニング |
| `skills/<name>/SKILL.md` | 個人 skill（`/rayrc:<name>`） | skill ごと |
| `docs/user-settings.example.json` | `~/.claude/settings.json` に入れる policy の値 | 運用値の調整 |

`docs/user-settings.example.json` を plugin root の `settings.json` にしてはいけない。
plugin の settings は `agent` / `subagentStatusLine` しか効かず、他のキーは読み込み時に捨てられる。
圧縮の閾値や env は user settings が持つ。

runtime state は `${XDG_STATE_HOME:-~/.local/state}/rayrc/compact-guard/`（`CG_HOME` で変更可）。
plugin ディレクトリと `~/.claude` の git 管理ツリーには何も書かない。

## 導入

1. このディレクトリを `~/.claude/skills/rayrc/` に置く（rayrc の `~/.claude` 実体の下）。
2. `~/.claude/settings.json` から、以前手で入れた compact-guard の `hooks` を消す。
   plugin の hook と settings の hook は別物として二重に走る。
3. `docs/user-settings.example.json` の値を `~/.claude/settings.json` にマージする。
4. 既存の skill を `skills/` に移す（`skills/README.md`）。
5. 依存: `bash`, `jq`, `awk`, `find`（macOS は `tac` がなくても `tail -r` で動く）。

## 確認

- Claude Code で `/plugin` → Installed に `rayrc@skills-dir` が出ること。出なければ Errors タブ。
- `/hooks` で各 hook の出どころが plugin になっていること。
- `/status` の Setting sources に `Enterprise managed settings` があれば、
  `strictPluginOnlyCustomization` / `strictKnownMarketplaces` で skills-dir plugin が
  エラーなしで無視されている可能性がある。
- 編集は次のセッション開始か `/reload-plugins` で反映。

## 運用

```bash
bash ~/.claude/skills/rayrc/scripts/compact-guard report   # ターン増分 p50/p90/p95 と推奨 autoCompactWindow
```
