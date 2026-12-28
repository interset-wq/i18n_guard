#!/usr/bin/env bash
# Validates i18n_guard against the bundled example project (or a compatible
# project directory passed as an argument). Mutations run on a disposable copy.
# Usage: example/dart_webview_app/validate.sh [project-dir]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
PROJECT_DIR="${1:-$SCRIPT_DIR/project}"
CONFIG_REL="example/dart_webview_app/i18n_guard.json"
CONFIG="$TOOL_ROOT/$CONFIG_REL"

if [ ! -d "$PROJECT_DIR" ]; then
  echo "Project directory not found: $PROJECT_DIR" >&2
  echo "Usage: $0 [project-dir]" >&2
  exit 2
fi
PROJECT_DIR="$(cd "$PROJECT_DIR" && pwd)"

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/i18n_guard_example.XXXXXX")"
cleanup() {
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

reset_copy() {
  rm -rf "$WORK_DIR/project"
  mkdir -p "$WORK_DIR/project"
  cp -R "$PROJECT_DIR"/. "$WORK_DIR/project"/
}

run_expect_violation() {
  local label="$1"
  local expected_code="$2"
  local expected_text="$3"
  set +e
  local output
  output="$(run_guard check --config "$CONFIG" --root "$WORK_DIR/project" --json 2>&1)"
  local status=$?
  set -e
  if [ "$status" -ne 1 ]; then
    printf '%s\n' "$output" >&2
    fail "$label: expected exit 1, got $status"
  fi
  if ! printf '%s\n' "$output" | grep -Fq "\"code\": \"$expected_code\""; then
    printf '%s\n' "$output" >&2
    fail "$label: expected diagnostic code $expected_code"
  fi
  if ! printf '%s\n' "$output" | grep -Fq "$expected_text"; then
    printf '%s\n' "$output" >&2
    fail "$label: expected output to contain $expected_text"
  fi
  echo "PASS: $label -> $expected_code ($expected_text)"
}

cd "$TOOL_ROOT"

GUARD_BIN="${I18N_GUARD_BIN:-}"
run_guard() {
  if [ -n "$GUARD_BIN" ]; then
    "$GUARD_BIN" "$@"
  else
    dart run bin/i18n_guard.dart "$@"
  fi
}

echo "[1/4] Clean run against the example project:"
if [ -n "$GUARD_BIN" ]; then
  echo "$ $GUARD_BIN check --config $CONFIG_REL --root $PROJECT_DIR"
else
  echo "$ dart run bin/i18n_guard.dart check --config $CONFIG_REL --root $PROJECT_DIR"
fi
if ! run_guard check --config "$CONFIG" --root "$PROJECT_DIR"; then
  fail "expected the bundled example project to pass"
fi

reset_copy
echo "[2/4] Mutation: remove a translation key from the non-default locale"
python3 - "$WORK_DIR/project/lib/i18n/zh.dart" <<'PY'
from pathlib import Path
import sys
path = Path(sys.argv[1])
text = path.read_text()
old = "  'action.cancel': '取消',\n"
if old not in text:
    raise SystemExit('target line not found')
path.write_text(text.replace(old, ''))
PY
run_expect_violation "missing translation" "missingLocaleKey" "action.cancel"

reset_copy
echo "[3/4] Mutation: introduce a placeholder mismatch"
python3 - "$WORK_DIR/project/lib/i18n/zh.dart" <<'PY'
from pathlib import Path
import sys
path = Path(sys.argv[1])
text = path.read_text()
old = "  'items.count': '{count} 个项目',"
new = "  'items.count': '{count} {unit} 个项目',"
if old not in text:
    raise SystemExit('target line not found')
path.write_text(text.replace(old, new))
PY
run_expect_violation "placeholder mismatch" "placeholderMismatch" "unexpected {unit}"

reset_copy
echo "[4/4] Mutation: add a missing source key and a hardcoded string literal"
cat > "$WORK_DIR/project/lib/src/mutation_probe.dart" <<'DART'
class MutationProbeContext {
  String s(String key) => key;
}

String missingKey(MutationProbeContext context) => context.s('mutation.missing.key');
const mutationHardcoded = '硬编码字符串';
DART
run_expect_violation "missing source key" "missingSourceKey" "mutation.missing.key"

reset_copy
printf "\nwindow.__probe = '前端硬编码';\n" >> "$WORK_DIR/project/assets/app.js"
run_expect_violation "hardcoded JS string" "hardcodedString" "前端硬编码"

echo "All example validation checks passed."
