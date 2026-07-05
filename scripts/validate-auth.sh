#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

PASS=0
FAIL=0

pass() { echo "✅ $1"; PASS=$((PASS + 1)); }
fail() { echo "❌ $1"; FAIL=$((FAIL + 1)); }

echo "=== Israela Auth Validation ==="

# 1) Phone normalization
node <<'NODE'
function toE164(phone) {
  let digits = phone.replace(/\D/g, "");
  if (digits.startsWith("972")) return `+${digits}`;
  if (digits.startsWith("0")) digits = digits.slice(1);
  return `+972${digits}`;
}
const cases = [
  ["0508989899", "+972508989899"],
  ["508989899", "+972508989899"],
  ["972508989899", "+972508989899"],
];
for (const [input, expected] of cases) {
  const got = toE164(input);
  if (got !== expected) {
    console.error(`Phone E164 failed: ${input} => ${got}, expected ${expected}`);
    process.exit(1);
  }
}
console.log("phone-e164-ok");
NODE
if [[ $? -eq 0 ]]; then pass "Phone E164 normalization (3 cases)"; else fail "Phone E164 normalization"; fi

# 2) Email validation pattern
node <<'NODE'
const pattern = /^[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}$/i;
const valid = ["test@gmail.com", "user.name@domain.co.il"];
const invalid = ["bad@", "@bad.com", "no-at.com"];
for (const email of valid) {
  if (!pattern.test(email)) { console.error(`Should be valid: ${email}`); process.exit(1); }
}
for (const email of invalid) {
  if (pattern.test(email)) { console.error(`Should be invalid: ${email}`); process.exit(1); }
}
console.log("email-validation-ok");
NODE
if [[ $? -eq 0 ]]; then pass "Email validation pattern (5 cases)"; else fail "Email validation pattern"; fi

# 3) Firebase functions syntax
if node --check "$ROOT/functions/index.js" >/dev/null 2>&1; then
  pass "Cloud Functions JavaScript syntax"
else
  fail "Cloud Functions JavaScript syntax"
fi

# 4) Xcode build
if xcodebuild -project "$ROOT/Israela.xcodeproj" -scheme "ישראלה" \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/israela-validate-build build >/tmp/israela-validate-build.log 2>&1; then
  pass "Xcode build (Release candidate)"
else
  fail "Xcode build — see /tmp/israela-validate-build.log"
fi

echo ""
echo "Results: $PASS passed, $FAIL failed"
if [[ $FAIL -gt 0 ]]; then exit 1; fi
echo "All auth validation checks passed."
