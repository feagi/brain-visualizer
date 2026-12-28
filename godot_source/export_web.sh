#!/bin/bash

set -euo pipefail

# Absolute project paths
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP_BASE="${EXPORT_TMP_BASE:-/tmp}"
TMP_STEM="brainviz-export--temp.$(date +%s)"
TMP_DIR="$TMP_BASE/$TMP_STEM"
TMP_PROJ="$TMP_DIR/project"

# Require explicit Godot binary path (no fallbacks)
GODOT_BIN="${GODOT_BIN:-}"
if [[ -z "$GODOT_BIN" ]]; then
  echo "ERROR: Set GODOT_BIN to your Godot 4 binary (e.g., /Applications/Godot.app/Contents/MacOS/Godot)." >&2
  exit 1
fi

# Opt-in: keep the .gdextension files that have a web entry (wasm32) and whose web library file
# is there, so the Rust GDExtensions ship in the web export. Default (flag absent) strips them all.
KEEP_WEB_EXT=0
ARGS=()
for a in "$@"; do
  case "$a" in
    --keep-web-extensions) KEEP_WEB_EXT=1 ;;
    *) ARGS+=("$a") ;;
  esac
done
set -- ${ARGS[@]+"${ARGS[@]}"}

# Output path: arg1 or default matching export preset location
OUT_PATH="${1:-$PROJECT_DIR/../../playground/public/static/godot/index.html}"
mkdir -p "$(dirname "$OUT_PATH")"

echo "Creating clean temp export project at $TMP_PROJ (excluding native GDExtensions)..."

# Create a clean temp project copy excluding native GDExtensions entirely
mkdir -p "$TMP_PROJ"
RSYNC_EXCL=(--exclude "addons/feagi_rust_deserializer/**")
if [[ $KEEP_WEB_EXT -ne 1 ]]; then
  RSYNC_EXCL+=(--exclude "addons/feagi_export_filter/**" --exclude "feagi_data_deserializer.gdextension" --exclude "libfeagi_data_deserializer.*")
fi
# With --keep-web-extensions the export filter plugin stays (it keeps manifests that have a
# web wasm32 entry and strips the rest) and the host dylibs stay so the editor can load the
# extensions during export; Godot does not ship host libraries in a Web export.
rsync -a --delete "${RSYNC_EXCL[@]}" "$PROJECT_DIR/" "$TMP_PROJ/"

# The export filter packs the ready-made circuits from next to the project
if [[ -d "$PROJECT_DIR/../circuits" ]]; then cp -R "$PROJECT_DIR/../circuits" "$TMP_DIR/circuits"; fi

# Sanitize temp project: remove any lingering GDExtensions/libs
echo "Sanitizing temp project (removing any *.gdextension and native libs)..."
if [[ $KEEP_WEB_EXT -eq 1 ]]; then
  echo "Keeping .gdextension files with a web entry (--keep-web-extensions)..."
  # A manifest also goes when a web library it names is not there: a desktop build of an extension
  # installs its manifest without the .wasm, and the export would fail on it
  while IFS= read -r f; do
    if ! grep -qE '^web\.[a-z]+\.wasm32' "$f"; then echo "$f"; rm -f "$f"; continue; fi
    while IFS= read -r lib; do
      if [[ ! -e "$(dirname "$f")/$lib" ]]; then echo "$f (web library $lib is missing)"; rm -f "$f"; break; fi
    done < <(sed -nE 's/^web\.[a-z]+\.wasm32[[:space:]]*=[[:space:]]*"([^"]*)".*/\1/p' "$f")
  done < <(find "$TMP_PROJ" -type f -name "*.gdextension")
else
  find "$TMP_PROJ" -type f -name "*.gdextension" -print -delete || true
fi
if [[ $KEEP_WEB_EXT -ne 1 ]]; then
find "$TMP_PROJ" -type f \( -name "libfeagi_data_deserializer.*" -o -name "feagi_data_deserializer.dll" -o -name "libfeagi_data_deserializer.so" \) -print -delete || true
fi
rm -rf "$TMP_PROJ/addons/feagi_rust_deserializer" 2>/dev/null || true

# Copy .godot cache but sanitize GDExtension references
if [ -d "$PROJECT_DIR/.godot" ]; then
    echo "Copying and sanitizing .godot cache..."
    cp -r "$PROJECT_DIR/.godot" "$TMP_PROJ/.godot"
    # Remove GDExtension cache entries to prevent loading errors
    if [[ $KEEP_WEB_EXT -ne 1 ]]; then
    find "$TMP_PROJ/.godot" -name "*feagi_data_deserializer*" -delete 2>/dev/null || true
    find "$TMP_PROJ/.godot" -name "*.gdextension*" -delete 2>/dev/null || true
    fi
    # Remove extension manager cache that tracks loaded extensions
    if [[ $KEEP_WEB_EXT -ne 1 ]]; then rm -f "$TMP_PROJ/.godot/extension_list.cfg" 2>/dev/null || true; fi
    rm -f "$TMP_PROJ/.godot/global_script_class_cache.cfg" 2>/dev/null || true
    # Clear any cached extension data
    if [[ $KEEP_WEB_EXT -ne 1 ]]; then
      find "$TMP_PROJ/.godot" -type f -name "*.cfg" -exec grep -l "feagi_data_deserializer\|FeagiDataDeserializer" {} \; -delete 2>/dev/null || true
    fi
fi

echo "Exporting to web..."
set +e
# Disable GDExtension loading explicitly during export
if [[ $KEEP_WEB_EXT -eq 1 ]]; then
  "$GODOT_BIN" --headless --path "$TMP_PROJ" --import >/dev/null 2>&1 || true
  "$GODOT_BIN" --headless --path "$TMP_PROJ" --export-release "Web" "$OUT_PATH"
else
GODOT_DISABLE_GDEXTENSIONS=1 GODOT_NO_EXTENSIONS=1 "$GODOT_BIN" --headless --path "$TMP_PROJ" --export-release "Web" "$OUT_PATH"
fi
EXPORT_STATUS=$?
set -e

# Cleanup temp project
echo "Cleaning up temp project..."
rm -rf "$TMP_DIR"

# Copy WASM assets alongside index.html so the browser can fetch them
echo "Copying WASM assets..."
OUT_DIR="$(dirname "$OUT_PATH")"
# Read the wasm dir from project settings; default to wasm/
WASM_DIR_SETTING=$(grep -E '^wasm_dir=' "$PROJECT_DIR/project.godot" | sed -E 's/^wasm_dir="(.*)"/\1/' || echo "")
WASM_DIR_REL=${WASM_DIR_SETTING:-wasm/}
# Normalize trailing slash
case "$WASM_DIR_REL" in
  */) : ;;
  *) WASM_DIR_REL="$WASM_DIR_REL/" ;;
esac
SRC_WASM_DIR="$PROJECT_DIR/$WASM_DIR_REL"
DEST_WASM_DIR="$OUT_DIR/$WASM_DIR_REL"

if [[ -d "$SRC_WASM_DIR" ]]; then
  mkdir -p "$DEST_WASM_DIR"
  echo "Copying WASM files from $SRC_WASM_DIR to $DEST_WASM_DIR"
  cp -f "$SRC_WASM_DIR/feagi_wasm_processing.js" "$DEST_WASM_DIR/" 2>/dev/null || echo "Warning: feagi_wasm_processing.js not found"
  cp -f "$SRC_WASM_DIR/feagi_wasm_processing_bg.wasm" "$DEST_WASM_DIR/" 2>/dev/null || echo "Warning: feagi_wasm_processing_bg.wasm not found"
else
  echo "Warning: WASM directory $SRC_WASM_DIR not found - web build may not have WASM decoder"
fi

if [[ $EXPORT_STATUS -eq 0 ]]; then
  echo "✅ Web export completed successfully!"
  echo "📁 Output: $OUT_PATH"
  if [[ -d "$DEST_WASM_DIR" ]]; then
    echo "🦀 WASM assets: $DEST_WASM_DIR"
  fi
else
  echo "❌ Web export failed with status $EXPORT_STATUS"
fi

exit $EXPORT_STATUS