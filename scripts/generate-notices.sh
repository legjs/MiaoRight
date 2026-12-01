#!/bin/bash
# Merge third-party license texts into one NOTICES file.
# 166 crates ship 309 license files, many of which are byte-identical
# (Apache-2.0/MIT boilerplate). Deduplicating by content keeps the
# notices complete while shrinking the app bundle.
set -euo pipefail
cd "$(dirname "$0")/.."

OUTPUT="${1:-build/THIRD-PARTY-NOTICES.txt}"
LICENSES="ThirdParty/dufs/licenses"
mkdir -p "$(dirname "$OUTPUT")"

{
  echo "MiaoRight — Third-party notices / 第三方组件许可"
  echo
  echo "This file aggregates the licenses of the third-party components bundled"
  echo "with MiaoRight. Originally each crate's license files shipped in a"
  echo "separate folder; identical texts are merged here once."
  echo "本文件汇总随妙右分发的第三方组件许可。相同文本只保留一份，内容完整。"
  echo
  echo "=== Components / 组件清单 ==="
  if [[ -f "$LICENSES/../Cargo.lock" ]]; then
    echo "Dufs helper crates (see Cargo.lock in the source offer):"
    grep -E '^name = ' "$LICENSES/../Cargo.lock" | sed 's/name = /  - /;s/"//g' | sort -u
    echo
  fi

  # 1) Unique texts, sorted for reproducible output.
  TMPDIR_N=$(mktemp -d)
  trap 'rm -rf "$TMPDIR_N"' EXIT
  find "$LICENSES" -type f -name 'LICENSE*' -o -type f -name 'COPYING*' -o -type f -name 'NOTICE*' | sort | while read -r f; do
    h=$(shasum -a 256 "$f" | awk '{print $1}')
    [[ -f "$TMPDIR_N/$h" ]] || cp "$f" "$TMPDIR_N/$h"
  done
  for f in "$TMPDIR_N"/*; do
    [[ -f "$f" ]] || continue
    echo "------------------------------------------------------------"
    echo
    cat "$f"
    echo
  done
} > "$OUTPUT"

echo "Notices written to $OUTPUT ($(du -h "$OUTPUT" | awk '{print $1}'))"
