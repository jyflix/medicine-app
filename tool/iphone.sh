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
    "  https://apps.apple.com/app/xcode/id497799835"
fi

# Apple refuses apps from an older one, and asks for a newer one every April:
# https://developer.apple.com/app-store/submitting/
major="$(sed -n 's/^Xcode \([0-9][0-9]*\).*/\1/p' <<< "$version")"
if [ "${major:-0}" -lt 26 ]; then
  stop "Xcode is too old. Apple only takes apps that were built with Xcode 26 or newer." \
    "Update it in the App Store, open it once, and start this again." \
    "If the App Store has nothing newer for you, macOS needs an update first."
fi

if ! xcodebuild -checkFirstLaunchStatus > /dev/null 2>&1; then
  stop "Xcode has not finished its first start." \
    "Open it once and let it install what it asks for, or do that here. Then start this again:" \
    "  sudo xcodebuild -runFirstLaunch"
fi

if ! command -v flutter > /dev/null; then
  stop "Flutter is missing. It turns the code into the app." \
    "Install it as this page says, open a new window of the Terminal, and start this again:" \
    "  https://docs.flutter.dev/get-started/install"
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

team="${1:-}"
if ! LC_ALL=C grep -Eqx '[A-Z0-9]{10}' <<< "$team"; then
  stop "Which team at Apple is the app for? Its ID has ten capital letters and digits." \
    "Sign in at https://developer.apple.com/account and look under \"Membership details\"." \
    "Then start this again with it:" \
    "  bash tool/iphone.sh A1B2C3D4E5"
fi

echo "Building the app for the App Store. This takes about ten minutes. It gets these settings:"
for name in PHARMACY_SERVER PHARMACY_NAME REVIEW_SERVER PRIVACY_POLICY TERMS_OF_USE SUPPORT_PAGE; do
  echo "  $name=${!name:-}"
done
echo "If one of them is wrong, press Ctrl and C, and look into docs/stores.md."
echo

# Flutter also ends without an error when it built the app but could not sign it for the App Store. So
# only a new file counts, and the old one has to go first.
rm -rf build/ios/ipa
FLUTTER_XCODE_DEVELOPMENT_TEAM="$team" flutter build ipa --release --dart-define=STORE=true \
  --dart-define=PHARMACY_SERVER="${PHARMACY_SERVER:-}" \
  --dart-define=PHARMACY_NAME="${PHARMACY_NAME:-}" \
  --dart-define=REVIEW_SERVER="${REVIEW_SERVER:-}" \
  --dart-define=PRIVACY_POLICY="${PRIVACY_POLICY:-}" \
  --dart-define=TERMS_OF_USE="${TERMS_OF_USE:-}" \
  --dart-define=SUPPORT_PAGE="${SUPPORT_PAGE:-}" || true
set -- build/ios/ipa/*.ipa
if [ ! -f "$1" ]; then
  stop "" "That did not work. The reason stands above, and docs/stores.md says what helps most often."
fi

echo
echo "Done. This is the app for the App Store:"
echo "  $PWD/$1"
echo "Drag it into Transporter, a free app from Apple:"
echo "  https://apps.apple.com/app/transporter/id1450874784"
echo "The app needs an entry in App Store Connect before that. docs/stores.md says how to make one."
open build/ios/ipa
