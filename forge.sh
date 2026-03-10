#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export FOUNDRY_HOME="$ROOT/.foundry"
export FOUNDRY_CACHE_PATH="$ROOT/cache"
export RUST_LOG="error"
mkdir -p "$FOUNDRY_HOME"
mkdir -p "$FOUNDRY_CACHE_PATH"
exec forge "$@"
