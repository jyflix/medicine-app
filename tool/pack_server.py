"""Packs the server into one file, for people who do not want to build it.

    python3 tool/pack_server.py

Makes build/server/upchaar-server-linux-x64.tar.gz, or arm64 on a computer with an ARM processor. It
holds the program, a few words to start with, and the licences of everything the program is made of.

It takes the Dart that comes with Flutter, because Flutter also has the texts for the parts of the
Dart runtime. GitHub runs this for every release.
"""

import json
import platform
import re
import shutil
import subprocess
import sys
import tarfile
from pathlib import Path
from urllib.parse import unquote, urlparse

ROOT = Path(__file__).resolve().parent.parent
SERVER = ROOT / "server"
TARGET = ROOT / "build" / "server"
ARCH = {"x86_64": "x64", "amd64": "x64", "aarch64": "arm64", "arm64": "arm64"}

# What the Dart runtime in the program is made of, by the names that Flutter's list of licences uses.
RUNTIME = {"boringssl", "dart", "double-conversion", "fiat", "icu", "perfetto", "zlib"}
LINE = "\n" + "-" * 80 + "\n"

README = """\
The server of Upchaar {version}, for Linux on {arch}

Have a look at it with a demo pharmacy that phones in the same Wi-Fi can share:

    ./pharmacy-server --demo

How to run it for a real pharmacy:

    https://github.com/jyflix/medicine-app/blob/v{version}/server/README.md

licences.txt has the licences of everything the program is made of.
"""


def dart(*args):
    """Runs Dart in the folder of the server and gives back what it prints."""
    program = Path(shutil.which("flutter")).resolve().parent / "dart"
    done = subprocess.run([program, *args], cwd=SERVER, stdout=subprocess.PIPE, text=True, check=False)
    if done.returncode:
        sys.exit(f"dart {args[0]} failed.")
    return done.stdout


def packages():
    """The packages that are part of the program, each with its folder. The tests need more."""
    known = {p["name"]: p for p in json.loads(dart("pub", "deps", "--json"))["packages"]}
    config = SERVER / ".dart_tool" / "package_config.json"
    folders = {}
    for package in json.loads(config.read_text(encoding="utf-8"))["packages"]:
        if package["rootUri"].startswith("file:"):
            folders[package["name"]] = Path(unquote(urlparse(package["rootUri"]).path))
    found, waiting = set(), ["pharmacy_server"]
    while waiting:
        name = waiting.pop()
        if name not in found:
            found.add(name)
            waiting += known[name]["directDependencies"]
    # Those without a folder in the cache are part of this repository.
    return sorted((name, folders[name]) for name in found if name in folders)


def licences():
    """All licence texts, the way Flutter writes them: names, an empty line, the text, a line."""
    sdk = Path(shutil.which("flutter")).resolve().parent / "cache"
    entries = [f"Dart\n\n{(sdk / 'dart-sdk' / 'LICENSE').read_text(encoding='utf-8').strip()}"]
    for name, folder in packages():
        entries.append(f"{name}\n\n{(folder / 'LICENSE').read_text(encoding='utf-8').strip()}")
    everything = (sdk / "pkg" / "sky_engine" / "LICENSE").read_text(encoding="utf-8")
    for entry in everything.split(LINE):
        names, _, text = entry.strip().partition("\n\n")
        parts = sorted(RUNTIME & set(names.split("\n")))
        if parts:
            entries.append("\n".join(parts) + "\n\n" + text)
    # The roads of the demo are in the program too.
    more = (ROOT / "licenses" / "more.txt").read_text(encoding="utf-8").split(LINE)
    entries += [entry.strip() for entry in more if entry.startswith("OpenStreetMap\n")]
    return LINE.join(entries) + "\n"


def main():
    if platform.system() != "Linux" or platform.machine().lower() not in ARCH:
        sys.exit("This has to run on Linux, on x64 or arm64.")
    if not shutil.which("flutter") or not shutil.which("dart"):
        sys.exit("Flutter has to be installed.")
    arch = ARCH[platform.machine().lower()]
    pubspec = (ROOT / "pubspec.yaml").read_text(encoding="utf-8")
    version = re.search(r"^version: ([^+\s]+)", pubspec, re.M)[1]

    folder = TARGET / "upchaar-server"
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    dart("pub", "get", "--enforce-lockfile")
    dart("compile", "exe", "bin/server.dart", "-o", str(folder / "pharmacy-server"))
    (folder / "README.txt").write_text(README.format(version=version, arch=arch), encoding="utf-8")
    (folder / "licences.txt").write_text(licences(), encoding="utf-8")

    def nobody(entry):
        """Leaves out who packed it."""
        entry.uid = entry.gid = 0
        entry.uname = entry.gname = "root"
        entry.mode = 0o755 if entry.isdir() or entry.name.endswith("/pharmacy-server") else 0o644
        return entry

    packed = TARGET / f"upchaar-server-linux-{arch}.tar.gz"
    with tarfile.open(packed, "w:gz") as tar:
        tar.add(folder, folder.name, filter=nobody)
    print(packed.relative_to(ROOT))


if __name__ == "__main__":
    main()
