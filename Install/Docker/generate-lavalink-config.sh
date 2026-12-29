#!/bin/sh
# generate-lavalink-config.sh
# Assembles lavalink.application.yml from a base template + extension plugin fragments.
#
# Each extension that needs a Lavalink plugin ships a lavalink.plugin.yml with:
#   plugin:        -> appended to lavalink.plugins[] array
#   pluginConfig:  -> deep-merged under top-level plugins: key
#   sources:       -> merged into lavalink.server.sources
#
# Usage: generate-lavalink-config.sh <extensions_dir> <output_dir> [base_config]

set -e

EXTENSIONS_DIR="${1:-.}"
OUTPUT_DIR="${2:-.}"
BASE_CONFIG="${3:-$OUTPUT_DIR/lavalink.base.yml}"
CONFIG_FILE="$OUTPUT_DIR/lavalink.application.yml"

# Verify base config exists
if [ ! -f "$BASE_CONFIG" ]; then
    echo "[lavalink-config] ERROR: Base config not found at $BASE_CONFIG"
    exit 1
fi

# Verify yq is available
if ! command -v yq >/dev/null 2>&1; then
    echo "[lavalink-config] ERROR: yq is required but not found"
    exit 1
fi

# yq -i replaces the inode. Work privately so the running Lavalink bind mount stays valid.
WORK_DIR=$(mktemp -d)
trap 'rm -rf "$WORK_DIR"' EXIT
OUTPUT_FILE="$WORK_DIR/lavalink.application.yml"
cp "$BASE_CONFIG" "$OUTPUT_FILE"
echo "[lavalink-config] Starting from base template: $BASE_CONFIG"

FRAGMENT_COUNT=0

# Scan each extension directory for lavalink.plugin.yml fragments
for ext_dir in "$EXTENSIONS_DIR"/*/; do
    # Skip if not a directory
    [ -d "$ext_dir" ] || continue

    ext_name="$(basename "$ext_dir")"

    # Skip disabled extensions
    case "$ext_name" in *.disabled) continue ;; esac

    fragment="$ext_dir/lavalink.plugin.yml"
    if [ ! -f "$fragment" ]; then
        # Usually a folder that is one level too deep (for example an unzipped download inside another folder)
        echo "[lavalink-config] Skipped $ext_name: no lavalink.plugin.yml directly inside it"
        continue
    fi

    echo "[lavalink-config] Merging fragment from: $ext_name"

    # 1. Append plugin dependency to lavalink.plugins[] array (if present)
    has_plugin=$(yq '.plugin // ""' "$fragment")
    if [ -n "$has_plugin" ] && [ "$has_plugin" != "null" ] && [ "$has_plugin" != "" ]; then
        yq -i ".lavalink.plugins += [load(\"$fragment\").plugin]" "$OUTPUT_FILE"
    fi

    # 2. Deep-merge plugin configuration under top-level 'plugins' (if present)
    has_config=$(yq '.pluginConfig // ""' "$fragment")
    if [ -n "$has_config" ] && [ "$has_config" != "null" ] && [ "$has_config" != "" ]; then
        yq -i ".plugins *= load(\"$fragment\").pluginConfig" "$OUTPUT_FILE"
    fi

    # 3. Merge source overrides into lavalink.server.sources (if present)
    has_sources=$(yq '.sources // ""' "$fragment")
    if [ -n "$has_sources" ] && [ "$has_sources" != "null" ] && [ "$has_sources" != "" ]; then
        yq -i ".lavalink.server.sources *= load(\"$fragment\").sources" "$OUTPUT_FILE"
    fi

    FRAGMENT_COUNT=$((FRAGMENT_COUNT + 1))
done

# Upgrade the legacy provider fragment without modifying an installed extension.
export LEGACY_YOUTUBE_PLUGIN="dev.lavalink.youtube:youtube-plugin:1.18.2"
legacy_count=$(yq '[.lavalink.plugins[] | select(.dependency == strenv(LEGACY_YOUTUBE_PLUGIN))] | length' "$OUTPUT_FILE")
if [ "$legacy_count" -gt 0 ]; then
    yq -i '
        (.lavalink.plugins[] | select(.dependency == strenv(LEGACY_YOUTUBE_PLUGIN)).dependency) =
            "dev.lavalink.youtube:youtube-plugin:2.0.0-rc.1" |
        (.plugins.youtube.oauth | select(.enabled == true and (.refreshToken // "") != "" and .tv == null)) |=
            (.tv = [.refreshToken]) |
        (.plugins.youtube.oauth | select(.enabled == true and (.refreshToken // "") == "" and
            .initialize == null and .tv == null and .vr == null)) |= (.initialize = "TV") |
        del(.plugins.youtube.oauth.enabled, .plugins.youtube.oauth.refreshToken) |
        del(.plugins.youtube.oauth | select(length == 0))
    ' "$OUTPUT_FILE"
fi

# Only replace the provider's shipped client order. Keep custom lists and signed-in TV playback.
youtube_count=$(yq '[.lavalink.plugins[] | select(.dependency == "dev.lavalink.youtube:youtube-plugin:2.0.0-rc.1")] | length' "$OUTPUT_FILE")
if [ "$youtube_count" -gt 0 ]; then
    yq -i '
        (.plugins.youtube | select(has("clients")) | select((.clients // [] | join(",")) == "TVHTML5_SIMPLY,MUSIC,ANDROID_VR,WEB,WEBEMBEDDED").clients) =
            ["MUSIC", "ANDROID_VR", "WEB", "WEBEMBEDDED"] |
        (.plugins.youtube | select(has("clients")) | select((.clients // [] | join(",")) == "TV,TVHTML5_SIMPLY,MUSIC,ANDROID_VR,WEB,WEBEMBEDDED").clients) =
            ["MUSIC", "ANDROID_VR", "TV", "WEB", "WEBEMBEDDED"]
    ' "$OUTPUT_FILE"
fi

# Deduplicate plugin dependencies (same plugin used by multiple extensions)
if [ "$FRAGMENT_COUNT" -gt 0 ]; then
    yq -i '.lavalink.plugins |= unique_by(.dependency)' "$OUTPUT_FILE"
    echo "[lavalink-config] Merged $FRAGMENT_COUNT extension fragment(s)"
else
    echo "[lavalink-config] No extension fragments found — using base config"
fi

if ! cmp -s "$OUTPUT_FILE" "$CONFIG_FILE"; then
    cat "$OUTPUT_FILE" > "$CONFIG_FILE"
fi
echo "[lavalink-config] Generated: $CONFIG_FILE"
