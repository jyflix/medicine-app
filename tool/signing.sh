#!/usr/bin/env bash
# Makes the key that the Android app is signed with, and gives a copy to GitHub.
#
#   bash tool/signing.sh
#
# A phone only installs a new version over the old one if both are signed with the same key. So this
# is done once, before the first release that people should be able to update.
#
# The key goes into the folder upchaar-signing in your home folder. Keep a copy of that folder in a
# safe place: without it nobody can ever update the app again, and whoever has it can publish updates
# in your name. It never goes into the repository.
#
# Needs keytool, which comes with Java, or openssl, which every Mac has. And gh, signed in as the owner
# of the repository. Without gh the key still works for apps that you build on this computer.
set -euo pipefail
cd "$(dirname "$0")/.."

folder="$HOME/upchaar-signing"
key="$folder/upchaar.jks"
password_file="$folder/password.txt"

# Runs a program that talks a lot. What it says is only shown when it fails.
quietly() {
  local words
  words="$("$@" 2>&1)" || {
    echo "$words" >&2
    return 1
  }
}

if [ -e "$key" ]; then
  echo "Using the key that is already in $folder."
else
  (
    umask 077
    mkdir -p "$folder"
    # Letters and digits only, so that it needs no quotes anywhere.
    LC_ALL=C tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 32 > "$password_file" || true
    # A Mac without Java has a keytool too, but all it does is to say that Java is missing.
    if keytool -help > /dev/null 2>&1; then
      quietly keytool -genkeypair -keystore "$key" -storetype PKCS12 -alias upchaar \
        -keyalg RSA -keysize 4096 -validity 10000 -dname "CN=Upchaar" \
        -storepass:file "$password_file"
    else
      # Settings of its own, because it stops when those of the computer are missing.
      printf '[req]\ndistinguished_name = name\n[name]\n' > "$folder/openssl.cnf"
      quietly openssl req -config "$folder/openssl.cnf" -x509 -newkey rsa:4096 -nodes -sha256 \
        -days 10000 -subj "/CN=Upchaar" -keyout "$folder/key.pem" -out "$folder/certificate.pem"
      quietly openssl pkcs12 -export -name upchaar -keypbe AES-256-CBC -certpbe AES-256-CBC \
        -macalg sha256 -inkey "$folder/key.pem" -in "$folder/certificate.pem" \
        -passout "file:$password_file" -out "$folder/new.jks"
      rm "$folder/key.pem" "$folder/certificate.pem" "$folder/openssl.cnf"
      mv "$folder/new.jks" "$key"
    fi
  )
  echo "Made a new key in $folder. Keep a copy of that folder in a safe place."
fi
password="$(cat "$password_file")"

# For apps built on this computer. Git ignores this file.
(
  umask 077
  printf 'storeFile=%s\nstorePassword=%s\nkeyAlias=upchaar\nkeyPassword=%s\n' \
    "$key" "$password" "$password" > android/key.properties
)
echo "Apps built on this computer are signed with it from now on."

# For the releases that GitHub builds.
if gh auth token > /dev/null 2>&1; then
  if base64 < "$key" | gh secret set ANDROID_KEYSTORE &&
    gh secret set ANDROID_KEYSTORE_PASSWORD < "$password_file"; then
    echo "GitHub signs the releases with it from now on."
  else
    echo "GitHub did not take it. That only works in a repository of your own." >&2
    echo "Apps that you build on this computer are signed with your key all the same." >&2
  fi
else
  echo "GitHub does not have it yet: install gh, run 'gh auth login', and start this again."
fi
