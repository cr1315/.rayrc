# git：リモートの host ごとにコミットのメールを変える

SCM（GitHub・GitLab・Bitbucket）は、コミットの作者のメールを、アカウントに登録した確認済みのメールと突き合わせて、作者を決める。
登録していないメールで書いたコミットは、誰のものでもない扱いになり、アイコンもリンクも付かない。
サーバーごとに別のメールを使っているなら、`user.email` も host ごとに切り替える。

## 書き方（git 2.36 以降）

`includeIf "hasconfig:remote.*.url:<glob>"` は、リポジトリのどれかの remote の URL が glob に一致したときだけ、`path` のファイルを読み込む。

```ini
# ~/.gitconfig
[user]
	name = Your Name
	email = default@example.com          # どれにも当たらないときの既定

[includeIf "hasconfig:remote.*.url:git@gitlab.example.com:*/**"]
	path = ~/.gitconfig.d/gitlab-example
[includeIf "hasconfig:remote.*.url:https://gitlab.example.com/**"]
	path = ~/.gitconfig.d/gitlab-example
[includeIf "hasconfig:remote.*.url:https://bitbucket.corp.example/**"]
	path = ~/.gitconfig.d/bitbucket-corp
[includeIf "hasconfig:remote.*.url:git@github.com:*/**"]
	path = ~/.gitconfig.d/github
```

```ini
# ~/.gitconfig.d/gitlab-example
[user]
	email = me@gitlab-account.example
```

- ssh（`git@host:path`）と https は別の URL なので、両方使うなら両方書く。
- glob は git の wildmatch。`**` が `/` をまたぐのは `/**` の形のときだけ。scp 形式（`git@host:group/proj.git`）に `git@host:**` と書くと一致しない（`:**` はただの `*` になり、`/` をまたがない）。`git@host:*/**` と書く。
- `https://user@host/...` のようにユーザー名が付いた URL は `https://host/**` に一致しないので、`https://*@host/**` も足す。
- 後に読んだ値が勝つ。既定の `[user]` は `includeIf` より前に書く。
- `path` の `~` は Windows でも `%HOME%`（無ければ `%USERPROFILE%`）に展開される。
- `hasconfig:remote.*.url` の中で、さらに remote を定義することはできない（git がエラーにする）。

## 確かめる（bash）

```bash
git --version                                   # 2.36 以上
git -C /path/to/repo config --show-origin user.email   # どのファイルの値が効いているか
```

## 過去のコミット

切り替えは、これからのコミットにしか効かない。過去のコミットに作者を付けるには、そのコミットで使ったメールを、SCM のアカウントに確認済みのメールとして足す（GitLab：Profile → Emails、GitHub：Settings → Emails、Bitbucket：アカウントの設定）。
