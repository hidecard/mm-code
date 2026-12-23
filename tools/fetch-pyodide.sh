#!/usr/bin/env bash
# Fetch pinned Pyodide core assets for Mm Code (Stream A: bundle these as Flutter assets).
# Pinned: pyodide 314.0.8 (CPython 3.14.2, MPL-2.0) from npm registry.
set -euo pipefail
VERSION="314.0.8"
cd "$(dirname "$0")"
mkdir -p core
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
(cd "$tmp" && npm pack "pyodide@${VERSION}" >/dev/null && tar xzf "pyodide-${VERSION}.tgz")
for f in pyodide.js pyodide.mjs pyodide.asm.mjs pyodide.asm.wasm python_stdlib.zip pyodide-lock.json; do
  cp "$tmp/package/$f" "core/$f"
done
curl -sL -o LICENSE-MPL-2.0.txt https://raw.githubusercontent.com/pyodide/pyodide/main/LICENSE
sha256sum core/* | tee SHA256SUMS.txt
du -sb core
