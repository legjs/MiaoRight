#!/bin/bash
# Rebuild the pinned Dufs helper for both supported Macs. Requires a Rust toolchain.
set -euo pipefail
cd "$(dirname "$0")/.."
SOURCE="ThirdParty/dufs/source"
for ARCH in aarch64 x86_64; do
  MACOSX_DEPLOYMENT_TARGET=14.0 cargo build --locked --release --no-default-features \
    --manifest-path "$SOURCE/Cargo.toml" --target "$ARCH-apple-darwin"
  cp "$SOURCE/target/$ARCH-apple-darwin/release/dufs" "ThirdParty/dufs/dufs-$ARCH"
done
METADATA="$(mktemp -t miaoright-dufs-metadata)"
trap 'rm -f "$METADATA"' EXIT
cargo metadata --locked --no-default-features --format-version 1 --filter-platform aarch64-apple-darwin \
  --manifest-path "$SOURCE/Cargo.toml" > "$METADATA"
python3 scripts/export-dufs-licenses.py "$METADATA"
(
  cd ThirdParty/dufs
  { printf '%s\n' dufs-aarch64 dufs-x86_64 source/Cargo.toml source/Cargo.lock; find source/src source/assets licenses -type f; } \
    | LC_ALL=C sort | while IFS= read -r path; do shasum -a 256 "$path"; done > SHA256SUMS
)
