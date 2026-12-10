# mise は Scoop で入れる（main bucket にある。取得と更新は Scoop に任せる）
# 今は本体だけ。shell への組み込み（activate / shims）は、使い方を決めるときに足す
__rayrc_scoop_install mise

# main.ps1 と同じ。install 中に後のモジュールが使う `mise exec`（43_claude の aws）も libs\bootstrap\mise に書く
$env:MISE_DATA_DIR           = Join-Path $__rayrc_data_dir 'data'
$env:MISE_CONFIG_DIR         = Join-Path $__rayrc_data_dir 'config'
$env:MISE_GLOBAL_CONFIG_FILE = Join-Path $env:MISE_CONFIG_DIR 'config.toml'
$env:MISE_CACHE_DIR          = Join-Path $__rayrc_data_dir 'cache'
$env:MISE_STATE_DIR          = Join-Path $__rayrc_data_dir 'state'
