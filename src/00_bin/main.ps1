# libs/bin を PATH の先頭に足す（bash / zsh の 00_bin/main.sh と同じ。C1）。libs/bin は entry（src/main.ps1）が作る
# Scoop で入れたものは Scoop の shims に任せる（D2）。libs/bin に入るのは、公式 installer と
# uv tool / pnpm で rayrc の data plane に置いたもの（uv / uvx / pipx / poetry / glances / http など）
__rayrc_path_prepend $__rayrc_bin_dir
