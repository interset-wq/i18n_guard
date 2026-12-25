#!/usr/bin/env bash
# Validates i18n_guard against a PullRead checkout and its temp copy.
# Usage: examples/pullread/validate.sh /path/to/pullread
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
PULLREAD_DIR="${1:-${PULLREAD_DIR:-$TOOL_ROOT/../pullread}}"

if [ ! -d "$PULLREAD_DIR" ]; then
  echo "PullRead checkout not found: $PULLREAD_DIR" >&2
  echo "Usage: $0 /path/to/pullread" >&2
  exit 2
fi
PULLREAD_DIR="$(cd "$PULLREAD_DIR" && pwd)"
CONFIG_REL="examples/pullread/i18n_guard.json"
CONFIG="$TOOL_ROOT/$CONFIG_REL"
TMP="$TOOL_ROOT/temp/pullread_validation"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

cd "$TOOL_ROOT"

echo "[1/5] Clean run against real PullRead (read-only):"
echo "$ dart run bin/i18n_guard.dart check --config $CONFIG_REL --root $PULLREAD_DIR"
if ! dart run bin/i18n_guard.dart check --config "$CONFIG_REL" --root "$PULLREAD_DIR"; then
  fail "expected the current PullRead tree to pass"
fi

reset_copy() {
  rm -rf "$TMP"
  mkdir -p "$TMP/assets/reader"
  cp -R "$PULLREAD_DIR/lib" "$TMP/lib"
  cp "$PULLREAD_DIR/assets/reader/reader.js" "$TMP/assets/reader/reader.js"
}

run_expect_violation() {
  local label="$1"
  local expected_code="$2"
  local expected_text="$3"
  set +e
  local output
  output="$(dart run bin/i18n_guard.dart check --config "$CONFIG_REL" --root "$TMP" --json 2>&1)"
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

reset_copy
echo "[2/5] Mutation: remove a Chinese translation (common.cancel)"
sed -i "/'common.cancel': '取消',/d" "$TMP/lib/src/i18n/app_strings_zh.dart"
if grep -Fq "'common.cancel'" "$TMP/lib/src/i18n/app_strings_zh.dart"; then
  fail "failed to remove common.cancel from the temp zh table"
fi
run_expect_violation "missing translation" "missingLocaleKey" "common.cancel"

reset_copy
echo "[3/5] Mutation: add an extra placeholder in Chinese (time.minutesAgo)"
sed -i "s/'time.minutesAgo': '{count} 分钟前',/'time.minutesAgo': '{count} {unit} 分钟前',/" "$TMP/lib/src/i18n/app_strings_zh.dart"
if ! grep -Fq "'time.minutesAgo': '{count} {unit} 分钟前'," "$TMP/lib/src/i18n/app_strings_zh.dart"; then
  fail "failed to mutate time.minutesAgo in the temp zh table"
fi
run_expect_violation "placeholder mismatch" "placeholderMismatch" "unexpected {unit}"

reset_copy
echo "[4/5] Mutation: add a literal source key missing from the table"
cat > "$TMP/lib/src/mutation_probe.dart" <<'EOF'
String mutationProbe(dynamic context) => context.s('mutation.missing.key');
EOF
run_expect_violation "missing source key" "missingSourceKey" "mutation.missing.key"

reset_copy
echo "[5/5] Mutations: add hardcoded CJK literals in Dart and WebView JS"
cat > "$TMP/lib/src/mutation_hardcoded.dart" <<'EOF'
const mutationHardcoded = '硬编码字符串';
EOF
run_expect_violation "hardcoded Dart string" "hardcodedString" "硬编码字符串"

printf "\nwindow.__i18nGuardProbe = '前端硬编码';\n" >> "$TMP/assets/reader/reader.js"
run_expect_violation "hardcoded JS string" "hardcodedString" "前端硬编码"

echo "All PullRead validation checks passed."
