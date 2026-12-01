# Dufs integration

Upstream: https://github.com/sigoden/dufs, v0.47.0, commit 225f2542670d8f5a58a9f5fe918791f0987759c8.
License: MIT (dual-licensed upstream under MIT OR Apache-2.0). Original notices are retained in source/.

MiaoRight adds src/miaoright.rs and a --miaoright entry point. It reuses the Dufs server for file/directory listing and downloads, with a native-managed multi-root router, password sessions, isolated grants, and atomic uploads. Original CLI behavior is retained. Crate license texts ship as a deduplicated THIRD-PARTY-NOTICES.txt in the app; corresponding source is offered via SOURCE-OFFER.txt.

Build helpers with scripts/build-dufs.sh. Rust is only needed by maintainers rebuilding the helpers, not app users. The normal app build verifies pinned architecture-specific helpers and their SHA-256 manifest.
