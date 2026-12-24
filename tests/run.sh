#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export TAGPAIR_ROOT="$ROOT"
exec timeout 60 nvim --headless --clean -l "$ROOT/tests/test_tagpair.lua"
