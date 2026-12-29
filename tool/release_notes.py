#!/usr/bin/env python3
"""Prints the notes of a release: its part of CHANGELOG.md, and which file is for whom.

    python3 tool/release_notes.py             # For the version in pubspec.yaml.
    python3 tool/release_notes.py 1.1.0       # Fails if pubspec.yaml has another version.
    python3 tool/release_notes.py --test-key  # Says that the Android app has no key of its own.

Ends with an error if CHANGELOG.md does not know the version either, so that a wrong tag is noticed
before anything is built.
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

FILES = """\
## Which file is for you

| File | For |
| --- | --- |
| `Upchaar-android.apk` | Android phones with Android 7 or later. Download it on the phone, open it, and allow your browser to install apps. |
| `Upchaar-google-play.aab` | Only for whoever puts the app into Google Play. A phone cannot open it. [How that goes]({docs}/docs/stores.md) |
| `upchaar-server-linux-x64.tar.gz` | The server of a pharmacy, for most Linux machines. [How to set it up]({docs}/server/README.md) |
| `upchaar-server-linux-arm64.tar.gz` | The same for ARM, such as a Raspberry Pi with a 64-bit system. |
| `Upchaar-film.mp4` | Anybody who wants to see it first: two minutes, without sound. |
| `SHA256SUMS.txt` | Check a download with `sha256sum --check --ignore-missing SHA256SUMS.txt`. |

The app opens with a demo pharmacy that runs on the phone itself: no server, no account.

There is no file for iPhones, because Apple only lets people install apps from the App Store or from their own computer. [How to put it on yours]({docs}/docs/phones.md#iphone)
"""

TEST_KEY = """
> [!NOTE]
> This Android app is signed with a test key. It is fine for a look around, but the next version cannot be installed over it. Remove this one first then.
"""


def section(version: str) -> str:
    """What CHANGELOG.md says about this version."""
    text = (ROOT / "CHANGELOG.md").read_text(encoding="utf-8")
    found = re.search(rf"^## \[{re.escape(version)}\].*?\n(.*?)(?=^## \[|^\[|\Z)", text, re.M | re.S)
    if not found:
        sys.exit(f"CHANGELOG.md has nothing about {version}.")
    return unwrap(found[1].strip())


def unwrap(text: str) -> str:
    """Joins the lines of each paragraph, because GitHub keeps every line break in a release."""
    lines: list[str] = []
    for line in text.splitlines():
        goes_on = line and lines and lines[-1] and not re.match(r"[-#>|]|\d+\. ", line)
        if goes_on:
            lines[-1] += " " + line.strip()
        else:
            lines.append(line)
    return "\n".join(lines)


def main() -> None:
    options = [a for a in sys.argv[1:] if a.startswith("--")]
    versions = [a for a in sys.argv[1:] if not a.startswith("--")]
    if len(versions) > 1 or set(options) - {"--test-key"}:
        sys.exit(__doc__)
    pubspec = (ROOT / "pubspec.yaml").read_text(encoding="utf-8")
    version = re.search(r"^version: ([^+\s]+)", pubspec, re.M)[1]
    if versions and versions[0] != version:
        sys.exit(f"pubspec.yaml says version {version}, and the release is {versions[0]}.")
    docs = f"https://github.com/jyflix/upchaar/blob/v{version}"
    files = FILES.format(docs=docs)
    if "--test-key" in options:
        # Google Play refuses that key, so the release has no bundle then.
        files = re.sub(r"^.*\.aab.*\n", "", files, flags=re.M) + TEST_KEY
    print(section(version))
    print()
    print(files.rstrip())


if __name__ == "__main__":
    main()
