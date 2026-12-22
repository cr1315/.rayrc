# rayrc — Claude Code plugin

rayrc が管理する Claude Code 向けツール一式。`~/.claude/skills/rayrc/` に置くだけで
`rayrc@skills-dir` として読み込まれる（in place、cache へのコピーなし、install 不要）。
編集は次のセッション開始か `/reload-plugins` で反映。

## 構成

| パス | 役割 | 変わる理由 |
|---|---|---|
| `.claude-plugin/plugin.json` | manifest（名前・`defaultEnabled`） | plugin のメタ情報 |
| `hooks/hooks.json` | hook の登録（どの event で何を呼ぶか） | 介入点の追加・変更 |
| `scripts/compact-guard` | 圧縮の先送り・transcript 退避・増分記録 | 仕組み |
| `prompts/compact-directives.md` | 圧縮時の要約指示 | 要約の質のチューニング |
| `skills/<name>/` | 個人 skill（呼び出しは `/rayrc:<name>`） | skill ごと |

### skills

| skill | 用途 | 起動 |
|---|---|---|
| `jira-writing` | Jira Cloud の説明・コメントを ADF で書く | 自動（課題 URL / キーで） |
| `remote-inquiry` | 届かない環境の実物を、ユーザーの PC 経由で読み取る | 自動（使う前にユーザーに確認） |
| `show-me` | 図・HTML で視覚的に説明する | 手動のみ（`disable-model-invocation`） |

skill から同梱スクリプトを実行するときは `${CLAUDE_SKILL_DIR}/scripts/...` と書く。
相対パスは project の cwd で解決されて壊れる。`${VAR:-default}` 形式は置換されない。

## policy（`~/.claude/settings.json` に置く）

plugin の settings は `agent` / `subagentStatusLine` しか効かないので、閾値と env は user settings が持つ。
plugin root に `settings.json` を置かない（置くと manifest の settings より優先される）。

```json
{
  "autoCompactWindow": 800000,
  "idleCompaction": true,
  "precomputeCompactionEnabled": true,
  "env": {
    "CG_CEILING": "900000",
    "CLAUDE_CODE_IDLE_COMPACT_MIN_TOKENS": "400000"
  }
}
```

- `autoCompactWindow`: ターン境界での発動点 ≈ W − 33K。ターン中の余白 = `CG_CEILING` − W + 33K が
  ターン増分の p95 を上回ること。`compact-guard report` が実測から推奨値を出す
  （2026-12-22 時点: p95 61K → 推奨 ≈ 871K）。
- `precomputeCompactionEnabled`: idle compaction の前提。Pro/Max/Ultra/Team では既定で有効だが、
  Bedrock では既定で off とみられる（untested）。有効にすると、idle 時に背景で要約の呼び出しが走る。
- `CLAUDE_CODE_IDLE_COMPACT_MIN_TOKENS`: 公開されていない。効かないなら削除する（untested）。

runtime state は `${XDG_STATE_HOME:-~/.local/state}/rayrc/compact-guard/`（`CG_HOME` で変更可）。
plugin ディレクトリと `~/.claude` の git 管理ツリーには何も書かない。生成物（`__pycache__` など）は `.gitignore` で除外。

## 既知の挙動

- PreCompact の stdout（`prompts/compact-directives.md`）は、圧縮指示として使われると同時に、
  `PreCompact [...] completed successfully:` として画面に出て、圧縮後の context にも残る。
  Claude Code の仕様で、`suppressOutput` は効かない。指示の冒頭のスコープ宣言で、以降のターンへの指示と取り違えないようにしている。
- 要約本体は「Compacted · … ›」を開くと見える。`[S0]`〜`[S5]` と `Full transcript:` がそろっていれば指示が効いている。

## 確認

- `/plugin` → Installed に `rayrc@skills-dir`。出なければ Errors タブ。
- `/hooks` で各 hook の出どころが plugin。
- `/status` の Setting sources に `Enterprise managed settings` があれば、
  `strictPluginOnlyCustomization` / `strictKnownMarketplaces` で黙って無視されている可能性がある。
- 依存: `bash`, `jq`, `awk`, `find`（macOS は `tac` がなくても `tail -r` で動く）。

## 運用

```bash
bash ~/.claude/skills/rayrc/scripts/compact-guard report   # ターン増分 p50/p90/p95 と推奨 autoCompactWindow
f=~/.local/state/rayrc/compact-guard/events.tsv; cut -f3,4,5 "$f" | sort | uniq -c   # defer / allow の実績
```
