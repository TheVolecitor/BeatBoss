#!/bin/bash
# Fixes audiotags 1.4.5 on iOS.
#
# The Rust library in ios.zip was built with flutter_rust_bridge 2.x (frb_* symbols),
# but the plugin's iOS glue code (bridge_generated.h) still references the old
# flutter_rust_bridge 1.x symbols (wire_read, wire_write, new_box_autoadd_tag_0, ...),
# which no longer exist -> "Undefined symbol: _wire_read" at link time.
#
# This rewrites the header so it references symbols that really exist in the library.
# It still keeps the library linked (Dart finds the symbols at runtime via FFI).
#
# Usage: patch_audiotags_ios.sh <path-to-audiotags-xxx/ios>
set -euo pipefail

IOS_DIR="$1"

HEADER='#include <stdint.h>
#include <stdlib.h>

// Real exports of libaudiotags.a (flutter_rust_bridge 2.7.0)
int32_t frb_get_rust_content_hash(void);
void frb_pde_ffi_dispatcher_primary(void);
void frb_pde_ffi_dispatcher_sync(void);
void frb_dart_fn_deliver_output(void);
void frb_init_frb_dart_api_dl(void);
void store_dart_post_cobject(void);

// Referencing the symbols here stops the linker from dropping them.
static int64_t dummy_method_to_enforce_bundling(void) {
    int64_t dummy_var = 0;
    dummy_var ^= ((int64_t) (void*) frb_get_rust_content_hash);
    dummy_var ^= ((int64_t) (void*) frb_pde_ffi_dispatcher_primary);
    dummy_var ^= ((int64_t) (void*) frb_pde_ffi_dispatcher_sync);
    dummy_var ^= ((int64_t) (void*) frb_dart_fn_deliver_output);
    dummy_var ^= ((int64_t) (void*) frb_init_frb_dart_api_dl);
    dummy_var ^= ((int64_t) (void*) store_dart_post_cobject);
    return dummy_var;
}
'

for f in "$IOS_DIR/Classes/bridge_generated.h" "$IOS_DIR/Runner/bridge_generated.h"; do
  mkdir -p "$(dirname "$f")"
  printf '%s\n' "$HEADER" > "$f"
  echo "Patched $f"
done

