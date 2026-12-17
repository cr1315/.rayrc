# 情報聞き込みの、ハブ（macOS の zsh）で貼るコマンドの並びのひな形。
# <...> をすべて実際の値に置き換えてから、ユーザーに渡す。変数は使わない（1 行ずつ単独で貼り直せるように）。
# 置き換えるものは snippet-template.ps1 と同じ（<A> <B> <scripts> <script> <result> <dest> <env>）。
#
# ssh.exe / scp.exe ではなく command ssh / command scp と書く（.exe は macOS には無い。
# command を付けると、ssh を独自の関数・エイリアスで包んでいても、OpenSSH の本体が呼ばれる）。
# ハブの一時置き場は /tmp/（どの Mac にも元からある）。
# スクリプトが複数なら、1〜2 行目と 6〜7 行目を、ファイルごとに 1 行ずつ増やす。

command scp <A>:<scripts>/<script> /tmp/
command scp /tmp/<script> <B>:
command ssh <B> "<env> OUT=<result> bash <script>"
command scp <B>:<result> /tmp/
command scp /tmp/<result> <A>:<dest>
command ssh <B> "rm -f <script> <result>"
rm -f /tmp/<script> /tmp/<result>
