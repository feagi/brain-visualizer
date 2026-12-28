#!/usr/bin/env bash
# Reproducible Brain Visualizer web export.
#
#   1. builds the three wasm GDExtensions (emscripten, no-thread) and copies them next to
#      their .gdextension files in godot_source/addons/FeagiCoreIntegration/
#   2. runs godot_source/export_web.sh --keep-web-extensions (headless "Web" export, from a
#      clean temp copy of godot_source)
#   3. clean-pck rule: the pck must come from this source tree, and must not contain the
#      diagnostic prints (VIZ-APPLY / WS-RX) that measurement copies add
#   4. copies the result into the Studio resource folder served by the studio-web:// scheme
#
# Usage: scripts/export_web.sh [--skip-rust] [--out DIR] [--no-studio-copy] [--with-zenoh]
#   --with-zenoh  also builds and ships feagi_zenoh_client (the new core's Zenoh client for the web),
#                 installs its .wasm and its manifest, and adds it to the checks. It is opt-in because the
#                 crate needs an unpublished feagi-core checkout next to this repository (../feagi-core),
#                 which the release build does not have. Without the flag nothing about the export changes.
# Env:   BV_WEB_RUST_TOOLCHAIN  rustup toolchain for the wasm builds (default: nightly; CI pins a dated one)
#        GODOT_BIN        Godot 4.7 binary (default: /Applications/Godot 4.7.app/...)
#        EMSDK            emsdk folder (default: ~/emsdk)
#        EXPORT_TMP_BASE  where the temp export project is made (default: $TMPDIR)
#        STUDIO_WEB_DIR   Studio resource folder (default: feagi-desktop/src-tauri/resources/brain-visualizer-web)
# Needs: rustup nightly with the wasm32-unknown-emscripten target and rust-src, emsdk, Godot 4.7.2
#        web export templates. Web build uses no threads, so no COOP/COEP headers are needed.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BV="$(cd "$HERE/.." && pwd)"
GODOT_SRC="$BV/godot_source"
EXT_SRC="$BV/rust_extensions"
EXT_DST="$GODOT_SRC/addons/FeagiCoreIntegration"
EXTENSIONS=(feagi_agent_client feagi_data_deserializer feagi_type_system)

SKIP_RUST=0
WITH_ZENOH=0
COPY_STUDIO=1
OUT=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --skip-rust) SKIP_RUST=1 ;;
    --no-studio-copy) COPY_STUDIO=0 ;;
    --with-zenoh) WITH_ZENOH=1 ;;
    --out) OUT="$2"; shift ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
  shift
done

if [[ $WITH_ZENOH -eq 1 ]]; then
  EXTENSIONS+=(feagi_zenoh_client)
fi

export GODOT_BIN="${GODOT_BIN:-/Applications/Godot 4.7.app/Contents/MacOS/Godot}"
[[ -x "$GODOT_BIN" ]] || { echo "ERROR: Godot binary not found: $GODOT_BIN (set GODOT_BIN)" >&2; exit 1; }
export EXPORT_TMP_BASE="${EXPORT_TMP_BASE:-${TMPDIR:-/tmp}}"
mkdir -p "$EXPORT_TMP_BASE"
OUT="${OUT:-$BV/exports/web}"
STUDIO_WEB_DIR="${STUDIO_WEB_DIR:-$BV/../feagi-desktop/src-tauri/resources/brain-visualizer-web}"

if [[ $SKIP_RUST -eq 0 ]]; then
  EMSDK_DIR="${EMSDK:-$HOME/emsdk}"
  [[ -f "$EMSDK_DIR/emsdk_env.sh" ]] || { echo "ERROR: emsdk not found at $EMSDK_DIR" >&2; exit 1; }
  # shellcheck disable=SC1091
  source "$EMSDK_DIR/emsdk_env.sh" >/dev/null 2>&1
  if [[ $WITH_ZENOH -eq 1 && ! -d "$BV/../feagi-core/crates/feagi-interop" ]]; then
    echo "ERROR: --with-zenoh needs a feagi-core checkout at $BV/../feagi-core (the crate depends on it by path)" >&2
    exit 1
  fi
  for ext in "${EXTENSIONS[@]}"; do
    echo "== building $ext (wasm32-unknown-emscripten, release)"
    # Each crate's .cargo/config.toml sets the side-module link args; nightly is needed for -Z flags.
    # -Zbuild-std is required: an extension built against the prebuilt std loads but its page
    # stops heartbeating (measured: FEAGI deregistered the agent on a 30 s stale heartbeat).
    (cd "$EXT_SRC/$ext" && CARGO_PROFILE_RELEASE_PANIC=abort cargo "+${BV_WEB_RUST_TOOLCHAIN:-nightly}" build --release --target wasm32-unknown-emscripten -Zbuild-std)
    cp -f "${CARGO_TARGET_DIR:-$EXT_SRC/$ext/target}/wasm32-unknown-emscripten/release/$ext.wasm" "$EXT_DST/$ext.wasm"
  done
fi
if [[ $WITH_ZENOH -eq 1 ]]; then
  [[ -s "$EXT_DST/feagi_zenoh_client.wasm" ]] || { echo "ERROR: $EXT_DST/feagi_zenoh_client.wasm is missing (run without --skip-rust)" >&2; exit 1; }
  # The manifest is installed with its library: a manifest without one is dropped from the export
  cp -f "$EXT_SRC/feagi_zenoh_client/feagi_zenoh_client.gdextension" "$EXT_DST/feagi_zenoh_client.gdextension"
fi

echo "== Godot web export -> $OUT"
rm -rf "$OUT"
mkdir -p "$OUT"
bash "$GODOT_SRC/export_web.sh" --keep-web-extensions "$OUT/index.html"

echo "== host reporter"
cp -f "$GODOT_SRC/web/host_report.js" "$OUT/host_report.js"

echo "== checks"
for f in index.html index.js index.pck index.wasm index.side.wasm host_report.js "${EXTENSIONS[@]/%/.wasm}"; do
  [[ -s "$OUT/$f" ]] || { echo "FAIL: missing or empty $OUT/$f" >&2; exit 1; }
done
for ext in "${EXTENSIONS[@]}"; do
  grep -q "$ext.wasm" "$OUT/index.html" || { echo "FAIL: index.html does not list $ext.wasm" >&2; exit 1; }
done
grep -q 'src="host_report.js"' "$OUT/index.html" || { echo "FAIL: index.html does not load host_report.js" >&2; exit 1; }
grep -q 'BV-HOST-REPORT v1' "$OUT/host_report.js" || { echo "FAIL: host_report.js lacks marker BV-HOST-REPORT v1" >&2; exit 1; }
if strings "$OUT/index.pck" | grep -qE 'VIZ-APPLY|WS-RX'; then
  echo "FAIL: index.pck contains diagnostic prints (VIZ-APPLY / WS-RX); export from a clean source tree" >&2
  exit 1
fi

if [[ $COPY_STUDIO -eq 1 ]]; then
  echo "== copy to $STUDIO_WEB_DIR"
  mkdir -p "$STUDIO_WEB_DIR"
  rsync -a --delete "$OUT/" "$STUDIO_WEB_DIR/"
fi
echo "OK: web export in $OUT ($(find "$OUT" -type f | wc -l | tr -d ' ') files)"
