#!/usr/bin/env bash
# Single gate for local refactoring and CI. Exits non-zero unless every suite passes.
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"
swift run --build-system native WorkspaceManagerCoreTestRunner
