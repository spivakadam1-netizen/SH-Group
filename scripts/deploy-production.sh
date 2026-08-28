#!/bin/bash
# Deploy Firebase resources required for app + admin portal.
# Run after local QA: ./scripts/validate-auth.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

echo "=== Israela production deploy ==="
echo "Project: israela-2e902"
echo ""

firebase use israela-2e902

echo "→ Firestore rules (required for map/friends/auth)"
firebase deploy --only firestore:rules

echo "→ Storage rules"
firebase deploy --only storage

echo "→ Cloud Functions (auth, registration, WhatsApp OTP)"
firebase deploy --only functions

echo "→ Admin portal hosting"
firebase deploy --only hosting

echo ""
echo "✅ Deploy complete."
echo "Admin: https://israela-2e902.web.app/admin"
echo "Console: https://console.firebase.google.com/project/israela-2e902"
