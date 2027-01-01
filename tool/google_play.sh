#!/usr/bin/env bash
# Builds the app for Google Play, without a signature:
#
#   bash tool/google_play.sh
#
# Nobody has to run this by hand, because GitHub does it and signs the file as well: docs/stores.md says
# how. What the app has to know about the pharmacy comes from PHARMACY_SERVER, PHARMACY_NAME,
# REVIEW_SERVER, PRIVACY_POLICY, TERMS_OF_USE and SUPPORT_PAGE. Without the first one it is only the demo.
set -euo pipefail
cd "$(dirname "$0")/.."

# Google takes every number once. The minutes since 1970 are always higher than the last ones.
flutter build appbundle --release --build-number=$(($(date +%s) / 60)) \
  --dart-define=STORE=true \
  --dart-define=PHARMACY_SERVER="${PHARMACY_SERVER:-}" \
  --dart-define=PHARMACY_NAME="${PHARMACY_NAME:-}" \
  --dart-define=REVIEW_SERVER="${REVIEW_SERVER:-}" \
  --dart-define=PRIVACY_POLICY="${PRIVACY_POLICY:-}" \
  --dart-define=TERMS_OF_USE="${TERMS_OF_USE:-}" \
  --dart-define=SUPPORT_PAGE="${SUPPORT_PAGE:-}"
