#!/bin/sh
# Run with Mike Farah yq on PATH.
set -eu

DOCKER_DIR="$(cd "$(dirname "$0")/Docker" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
PROVIDER="$WORK/extensions/YouTube"
FRAGMENT="$PROVIDER/lavalink.plugin.yml"
OUTPUT="$WORK/output/lavalink.application.yml"
mkdir -p "$PROVIDER" "$WORK/output"

generate() {
    sh "$DOCKER_DIR/generate-lavalink-config.sh" "$WORK/extensions" "$WORK/output" "$DOCKER_DIR/lavalink.base.yml"
}

assert_config() {
    if ! yq -e "$1" "$OUTPUT" >/dev/null; then
        echo "Failed Lavalink config assertion: $1" >&2
        exit 1
    fi
}

generate
assert_config '((.lavalink.plugins | length) == 0) and (.lavalink.server.sources.youtube == false)'
ln "$OUTPUT" "$WORK/mounted-config"

cat > "$FRAGMENT" <<'EOF'
plugin:
  dependency: dev.lavalink.youtube:youtube-plugin:1.18.2
  snapshot: false
pluginConfig:
  youtube:
    clients: [TV, MUSIC, ANDROID_VR]
    oauth:
      enabled: false
      refreshToken: ""
EOF

generate
assert_config '.lavalink.plugins[0].dependency == "dev.lavalink.youtube:youtube-plugin:2.0.0-rc.1"'
cmp "$WORK/mounted-config" "$OUTPUT"
assert_config '.plugins.youtube | (.clients[0] == "TV") and (has("oauth") | not)'

yq -i '.pluginConfig.youtube.oauth.enabled = true' "$FRAGMENT"
generate
assert_config '.plugins.youtube.oauth.initialize == "TV"'

yq -i '.pluginConfig.youtube.oauth.refreshToken = "fixture-token"' "$FRAGMENT"
generate
assert_config '(.plugins.youtube.oauth.tv[0] == "fixture-token") and (.plugins.youtube.oauth.initialize == null)'
assert_config '.plugins.youtube.oauth | (has("enabled") or has("refreshToken")) | not'

yq -i '.pluginConfig.youtube.clients = ["TV", "TVHTML5_SIMPLY", "MUSIC", "ANDROID_VR", "WEB", "WEBEMBEDDED"]' "$FRAGMENT"
generate
assert_config '(.plugins.youtube.clients | join(",")) == "MUSIC,ANDROID_VR,TV,WEB,WEBEMBEDDED"'
assert_config '.plugins.youtube.oauth.tv[0] == "fixture-token"'

yq -i 'del(.pluginConfig.youtube.clients[0]) | .pluginConfig.youtube.oauth = {"vr": ["fixture-vr"]}' "$FRAGMENT"
generate
assert_config '(.plugins.youtube.clients | join(",")) == "MUSIC,ANDROID_VR,WEB,WEBEMBEDDED"'
assert_config '.plugins.youtube.oauth.vr[0] == "fixture-vr"'

yq -i 'del(.pluginConfig.youtube.clients)' "$FRAGMENT"
generate
assert_config '.plugins.youtube | has("clients") | not'

yq -i '.plugin.dependency = "dev.lavalink.youtube:youtube-plugin:2.0.0-rc.2" |
    .pluginConfig.youtube.oauth = {"vr": ["fixture-token"]}' "$FRAGMENT"
generate
assert_config '.lavalink.plugins[0].dependency == "dev.lavalink.youtube:youtube-plugin:2.0.0-rc.2"'
assert_config '.plugins.youtube.oauth.vr[0] == "fixture-token"'

echo "Lavalink config tests passed."
