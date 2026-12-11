# Jira Cloud の書式（ADF）の要点

`scripts/jira_adf.py` が前提にしている事実と、実際につまずいたこと。

## 目次

1. 書ける Markdown（スクリプトが ADF に変えるもの）
2. ADF の制約（公式の仕様から）
3. API の使い方
4. 実際につまずいたこと

## 1. 書ける Markdown

| 書き方 | ADF | 注意 |
|---|---|---|
| `## 見出し`（`#`〜`######`） | heading | |
| 空行で区切った行のまとまり | paragraph | 続いた行は、日本語どうしなら空白なしで、それ以外は空白 1 つでつなぐ。行末に空白 2 つか `\` で改行 |
| `**太字**` | strong | 日本語に直接つながってよい（wiki 記法と違って崩れない） |
| `` `コード` `` | code | 太字と重ねられない（ADF の規則で、code と組めるのは link だけ）。重ねた場合は code だけが残る |
| `[文字](URL)`、裸の `https://...` | link | 裸の URL は、空白・全角の句読点・閉じ括弧の手前までをリンクにする |
| `- 項目`、`1. 項目` | bulletList / orderedList | 字下げ（2 文字以上）で入れ子。番号付きの中に箇条書き、もできる |
| `\| a \| b \|` と `\|---\|---\|` | table | 1 行目が見出し。セルの中の `\|` は `\\|`、改行は `<br>` |
| ```` ```text ```` 〜 ```` ``` ```` | codeBlock | 言語を付けると色が付く。図の代わりの矢印の図もここに |
| `> 文` | blockquote | 元の説明を残すときなどに |
| `> [!WARNING] 見出し` に続く `> ` の行 | panel | INFO・NOTE・WARNING・SUCCESS・ERROR。中に置けるのは段落・リスト・見出しだけ |
| `![説明](figure.png)` だけの行 | mediaSingle | チケットに同じファイル名の添付が要る。中央、本文の幅の 70% で置く。`{width=60}`（1〜100）で幅を、`{layout=wide}`・`{layout=full-width}` で全幅を指定できる（このときは幅の指定が無視される） |
| `---` | rule | |
| `\*` `` \` `` `\[` `\|` | 記号そのもの | |

書けないもの：表のセルの中の画像（ADF では、セルに置けるのは mediaGroup で、mediaSingle は置けない）、見出しの番号の自動付与、文字の色。必要になったら、スクリプトに足す。

## 2. ADF の制約（公式の仕様から）

- 文書は `{"version": 1, "type": "doc", "content": [...]}`。
- `code` の印と組み合わせられるのは `link` だけ。
- `mediaSingle` の属性：`layout`（`center`・`wide`・`full-width`・`wrap-left`・`wrap-right`・`align-start`・`align-end`）、`width`（0〜100 の割合。`wide` と `full-width` では無視される）、`widthType`（`percentage` か `pixel`）。
- 中の `media`：`type: file`、`id`（media のファイルの UUID。添付の ID ではない）、`collection: ""`、`width`・`height`（元の画像の大きさ）、`alt`。
- `panel` の種類は `info`・`note`・`warning`・`success`・`error`。
- 表のセルに置けるもの：段落、リスト、コードブロック、見出し、引用、パネル、mediaGroup、nestedExpand、rule。表はモバイルでは表示されない。

公式：`https://developer.atlassian.com/cloud/jira/platform/apis/document/structure/` と、各ノードのページ（`.../document/nodes/<名前>/`、`.../document/marks/<名前>/`）。

## 3. API の使い方

| すること | 呼び出し |
|---|---|
| 読む | `GET /rest/api/3/issue/{key}?fields=...`（説明は ADF で返る） |
| 説明を置き換える | `PUT /rest/api/3/issue/{key}`、本文 `{"fields": {"description": <ADF>}}`。成功は 204 |
| コメントを足す | `POST /rest/api/3/issue/{key}/comment`、本文 `{"body": <ADF>}` |
| 添付する | `POST /rest/api/3/issue/{key}/attachments`、ヘッダ `X-Atlassian-Token: no-check`、multipart の `file` |
| 添付から media の UUID を引く | `GET /rest/api/3/attachment/content/{添付の ID}` をリダイレクトさせずに送る。303 の `Location`（`https://api.media.atlassian.com/file/<UUID>/binary?...`）の `<UUID>` |
| 権限を見る | `GET /rest/api/2/mypermissions?projectKey=...&permissions=EDIT_ISSUES,CREATE_ATTACHMENTS` |

- 認証は Basic（メールアドレスと API トークン）。API トークンはサイトではなく Atlassian のアカウントに付く。
- 見えないチケットや、認証なしの問い合わせには、403 ではなく 404 が返る。404 なら、まず認証を疑う。
- `Location` の URL には一時的なトークンが付いている。ログや結果に出すときは伏せる。

## 4. 実際につまずいたこと

| 日付 | 場面 | 起きたこと | どうするか |
|---|---|---|---|
| 2026-12-02 | v2 の API に wiki 記法で説明を送った | `（{{stg}} の`・`*戻し方*：`・表のセルの中の `{{https://...}}` などが、記号のまま表示された。保存された ADF を見ると、ただの文字になっていた | wiki 記法は使わない。Markdown → ADF で v3 に送る |
| 2026-12-02 | wiki 記法の `!図.png\|width=1000!` | ADF に `width: 1000, height: 183` で保存され、小さく潰れて表示された（元は 3200×2950） | ADF の `media` に元の大きさを入れ、`mediaSingle` の `width` は割合で指定する |
| 2026-12-02 | 送ったあとの確かめ | v2 の `renderedFields`（古い画面の HTML）は崩れていないように見えたが、新しい画面では崩れていた | 確かめるのは、v3 で読み直した ADF。HTML の見た目では判断しない |
| 2026-12-02 | 表示の確かめで `<img>` をファイル名で探した | 見つからず、崩れたと誤判定した。`src` は添付の ID の URL だった | 画像は、ADF の `mediaSingle` の有無と属性で確かめる |
| 2026-12-02 | 全体像の図を、サムネイルの大きさで置いた | 目に入らず、図が説明の助けにならなかった | 重心になる図は、本文の幅の 6〜7 割で置く（既定 70%） |
| 2026-12-03 | 全体像の図を、冒頭の 2 行の直後に前置きなしで置いた | 「いきなり出てきて、え？となる」と言われた | 図は、筋の中でその話をする章（構成の図なら「構成」の先頭）に、1〜2 文の前置きを付けて置く |
| 2026-12-04 | ユーザーの既存のコメント（メンションだけ）に本文を書いてほしいと頼まれた | `jira_adf.py comment` は POST（新規）しかない。「足すことしかできない」と伝えたら、GUI に Edit があるのに、と戸惑われた | 既存のコメントは `PUT /rest/api/3/issue/{key}/comment/{id}`（本文 `{"body": <ADF>}`、成功は 200）で更新できる。前の中身を `logs/` に控え、メンションの段落を残して、その後ろに本文をつなぐ。説明するときは「スクリプトにない」と「API でできない」を混ぜない |
