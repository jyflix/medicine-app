#!/usr/bin/env bash
# Builds the app for the App Store, on a Mac with Xcode and Flutter.
#
#   bash tool/iphone.sh A1B2C3D4E5
#
# A1B2C3D4E5 stands for the ID of your team at Apple. Sign in at https://developer.apple.com/account and
# look under "Membership details".
#
# What the app has to know about the pharmacy comes from PHARMACY_SERVER, PHARMACY_NAME, REVIEW_SERVER,
# PRIVACY_POLICY, TERMS_OF_USE and SUPPORT_PAGE. docs/stores.md says what they mean and how to set them.
#
# If something is missing on this Mac, the script ends and says how to get it. It only uses what every
# Mac has, so nothing here may be newer than bash 3.2.
set -euo pipefail
cd "$(dirname "$0")/.."

# Ends with the reason and the way out, one line for each argument.
stop() {
  printf '%s\n' "$@" >&2
  exit 1
}

if [ "$(uname -s)" != Darwin ]; then
  stop "This needs a Mac, because Apple's tools for iPhone apps do not run anywhere else."
fi

# This comes first, because until somebody has accepted the licence, Xcode's programs only talk about that.
case "$(xcrun clang 2>&1 || true)" in
  *license*)
    stop "Nobody has accepted the licence of Xcode on this Mac yet." \
      "Read it, type agree at the end, and start this again:" \
      "  sudo xcodebuild -license"
    ;;
esac

if ! version="$(xcodebuild -version 2> /dev/null)"; then
  if [ -d /Applications/Xcode.app ]; then
    stop "Xcode is there, but this Mac uses a smaller set of tools instead." \
      "Tell it to use Xcode, and start this again:" \
      "  sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer"
  fi
  stop "Xcode is missing. It is free, but big, so give it an hour." \
    "Get it from the App Store, open it once, choose iOS if it asks what you build for, and start this again:" \
    "  https://apps.apple.com/app/xcode/id497799835" \
    "The App Store does not offer it for this Mac? docs/stores.md says what to do then."
fi

# Apple refuses apps from an older one, and asks for a newer one every April:
# https://developer.apple.com/app-store/submitting/
major="$(sed -n 's/^Xcode \([0-9][0-9]*\).*/\1/p' <<< "$version")"
if [ "${major:-0}" -lt 26 ]; then
  stop "Xcode is too old. Apple only takes apps that were built with Xcode 26 or newer." \
    "Update it in the App Store, open it once, and start this again." \
    "The App Store has nothing newer for you? docs/stores.md says what to do then."
fi

if ! xcodebuild -checkFirstLaunchStatus > /dev/null 2>&1; then
  stop "Xcode has not finished its first start." \
    "Open it once and let it install what it asks for, or do that here. Then start this again:" \
    "  sudo xcodebuild -runFirstLaunch"
fi

# The version that the project is tested with.
tested="$(sed -n 's/^ *default: \([0-9.]*\)$/\1/p' .github/actions/flutter/action.yml 2> /dev/null || true)"
tested="${tested:-stable}"
if ! command -v flutter > /dev/null; then
  stop "Flutter is missing. It turns the code into the app." \
    "Get it like this, and start this again:" \
    "  git clone --depth 1 --branch $tested https://github.com/flutter/flutter.git ~/flutter" \
    "  echo 'export PATH=\"\$HOME/flutter/bin:\$PATH\"' >> ~/.zprofile" \
    "  source ~/.zprofile"
fi
version="$(flutter --version | sed -n 's/^Flutter \([0-9][0-9]*\.[0-9][0-9]*\).*/\1/p')"
major="${version%.*}"
minor="${version#*.}"
if [ "${major:-0}" -lt 3 ] || { [ "$major" -eq 3 ] && [ "$minor" -lt 50 ]; }; then
  stop "Flutter is too old. The app needs 3.50 or newer." \
    "Update it, and start this again:" \
    "  flutter upgrade"
fi

if [ ! -f pubspec.yaml ] || [ ! -d ios/Runner.xcodeproj ]; then
  stop "This script only works inside the project, and the rest of the project is not here." \
    "Get all of it, and start the script in there:" \
    "  git clone https://github.com/jyflix/upchaar.git" \
    "  cd upchaar"
fi

team="$(tr '[:lower:]' '[:upper:]' <<< "${1:-}")"
if ! LC_ALL=C grep -Eqx '[A-Z0-9]{10}' <<< "$team"; then
  stop "Which team at Apple is the app for? Its ID has ten capital letters and digits." \
    "Sign in at https://developer.apple.com/account and look under \"Membership details\"." \
    "Then start this again with it:" \
    "  bash tool/iphone.sh A1B2C3D4E5"
fi

# Apple refuses an app that is only a demo, and its people have to get in. So both servers have to answer.
for name in PHARMACY_SERVER REVIEW_SERVER; do
  address="${!name:-}"
  if [ -z "$address" ] && [ "$name" = PHARMACY_SERVER ]; then
    stop "Which pharmacy is the app for? Without one it is only a demo, and Apple refuses demos." \
      "A new window knows none of the settings. Type all six with your own addresses, and start this again:" \
      "  export PHARMACY_SERVER=\"https://shop.example.com\"" \
      "  export PHARMACY_NAME=\"Asha Medicals\"" \
      "  export REVIEW_SERVER=\"https://try.example.com\"" \
      "  export PRIVACY_POLICY=\"https://example.com/privacy\"" \
      "  export TERMS_OF_USE=\"https://example.com/terms\"" \
      "  export SUPPORT_PAGE=\"https://example.com/help\""
  fi
  case "$address" in
    http://*) stop "$name has to begin with https://, because the app from a store takes no other address." ;;
  esac
  address="${address#https://}"
  address="${address%/}"
  if [ -n "$address" ] && ! curl -fsS --max-time 20 "https://$address/v1/hello" | grep '"app"' > /dev/null; then
    stop "No pharmacy answers at https://$address, and the app needs it. Is $name right, and does the server run?" \
      "If this page does not open in a browser either, look into server/README.md. What REVIEW_SERVER is for and" \
      "how to set it up stands under \"What the reviewers need\" in docs/stores.md." \
      "  https://$address/v1/hello"
  fi
  if [ "$name" = PHARMACY_SERVER ]; then
    shop="$address"
  elif [ "$address" = "$shop" ]; then
    stop "REVIEW_SERVER is the address of your real pharmacy, and Apple's people have no account there." \
      "It needs the second address, the one with the demo. See \"What the reviewers need\" in docs/stores.md."
  elif [ -z "$address" ]; then
    echo "REVIEW_SERVER is empty. So Apple's people need an account at your real pharmacy, or they refuse the app."
  fi
done
# Apple opens these pages too. Some websites refuse a program like this one, so it only says so.
for name in PRIVACY_POLICY TERMS_OF_USE SUPPORT_PAGE; do
  page="${!name:-}"
  case "$page" in
    http://*) stop "$name has to begin with https://, because the app opens no other address." ;;
  esac
  if [ -n "$page" ] && ! curl -fsSL --max-time 20 "$page" > /dev/null 2>&1; then
    echo "$name did not open from here. Look at it in your browser, because Apple does: $page"
  fi
done

echo "Building the app for the App Store. This takes about ten minutes. It gets these settings:"
for name in PHARMACY_SERVER PHARMACY_NAME REVIEW_SERVER PRIVACY_POLICY TERMS_OF_USE SUPPORT_PAGE; do
  echo "  $name=${!name:-}"
done
echo "If one of them is wrong, press Ctrl and C, and look into docs/stores.md."
echo

# Flutter also ends without an error when it built the app but could not sign it for the App Store. So
# only a new file counts, and the old one has to go first.
rm -rf build/ios/ipa
# Apple takes every number once. The minutes since 1970 are always higher than the last ones.
FLUTTER_XCODE_DEVELOPMENT_TEAM="$team" flutter build ipa --release --build-number=$(($(date +%s) / 60)) \
  --dart-define=STORE=true \
  --dart-define=PHARMACY_SERVER="${PHARMACY_SERVER:-}" \
  --dart-define=PHARMACY_NAME="${PHARMACY_NAME:-}" \
  --dart-define=REVIEW_SERVER="${REVIEW_SERVER:-}" \
  --dart-define=PRIVACY_POLICY="${PRIVACY_POLICY:-}" \
  --dart-define=TERMS_OF_USE="${TERMS_OF_USE:-}" \
  --dart-define=SUPPORT_PAGE="${SUPPORT_PAGE:-}" || true
set -- build/ios/ipa/*.ipa
if [ ! -f "$1" ]; then
  stop "" "That did not work. The reason stands above, and docs/stores.md says what helps most often." \
    "If it says that your team has no devices, tell Apple one iPhone or iPad first. Any will do:" \
    "  https://developer.apple.com/account/resources/devices/add"
fi

echo
echo "Done. This is the app for the App Store:"
echo "  $PWD/$1"
echo "Drag it into Transporter, a free app from Apple:"
echo "  https://apps.apple.com/app/transporter/id1450874784"
echo "The app needs an entry in App Store Connect before that. docs/stores.md says how to make one."
open build/ios/ipa
