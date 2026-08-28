#!/bin/bash
# Fail if likely secrets are tracked or present in the working tree.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

PASS=0
FAIL=0

pass() { echo "✅ $1"; PASS=$((PASS + 1)); }
fail() { echo "❌ $1"; FAIL=$((FAIL + 1)); }

echo "=== Secret / credential scan ==="

# 1) Never commit Firebase env files with secrets
for env_file in functions/.env functions/.env.*; do
  if [[ -f "$env_file" ]]; then
    if git check-ignore -q "$env_file" 2>/dev/null; then
      pass "Ignored env file: $env_file"
    elif git ls-files --error-unmatch "$env_file" >/dev/null 2>&1; then
      fail "Tracked env file must not be committed: $env_file"
    else
      if grep -qE 'SMTP_PASS|API_KEY|PRIVATE_KEY|SECRET=' "$env_file" 2>/dev/null; then
        pass "Local env present (untracked): $env_file"
      fi
    fi
  fi
done

# 2) Block common secret patterns in tracked files (exclude node_modules)
TRACKED="$(git ls-files 2>/dev/null || true)"
if [[ -n "$TRACKED" ]]; then
  FILTERED="$(echo "$TRACKED" | grep -v node_modules | grep -v '\.pbxproj' || true)"
  if echo "$FILTERED" | xargs grep -lE 'SMTP_PASS\s*=\s*[^[:space:]]+' 2>/dev/null | grep -q .; then
    fail "SMTP_PASS value found in tracked files"
  else
    pass "No SMTP_PASS values in tracked files"
  fi

  if echo "$FILTERED" | xargs grep -lE 'PHONE_AUTH_BYPASS_CODE\s*=\s*[0-9]{6}' 2>/dev/null | grep -q .; then
    fail "PHONE_AUTH_BYPASS_CODE value found in tracked files"
  else
    pass "No phone auth bypass codes in tracked files"
  fi

  if echo "$FILTERED" | xargs grep -lE 'WHATSAPP_ACCESS_TOKEN\s*=\s*[^[:space:]]+' 2>/dev/null | grep -q .; then
    fail "WHATSAPP_ACCESS_TOKEN value found in tracked files"
  else
    pass "No WhatsApp tokens in tracked files"
  fi

  if echo "$FILTERED" | xargs grep -lE 'BEGIN (RSA |OPENSSH )?PRIVATE KEY' 2>/dev/null | grep -q .; then
    fail "Private key material found in tracked files"
  else
    pass "No private keys in tracked files"
  fi

  if echo "$FILTERED" | xargs grep -lE 'AIza[0-9A-Za-z_-]{20,}' 2>/dev/null | grep -v GoogleService-Info.plist | grep -q .; then
    fail "Possible Google API key in tracked files (outside GoogleService-Info.plist)"
  else
    pass "No stray Google API keys in tracked files"
  fi
else
  pass "No git tracked files to scan"
fi

# 3) .gitignore should list env files
if [[ -f .gitignore ]] && grep -qE '\.env' .gitignore; then
  pass ".gitignore includes .env patterns"
else
  fail "Add functions/.env* to .gitignore"
fi

echo ""
echo "Results: $PASS passed, $FAIL failed"
if [[ $FAIL -gt 0 ]]; then
  exit 1
fi
echo "Secret scan passed."
