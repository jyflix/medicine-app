"""Finds links in the documents that lead nowhere.

Run from anywhere, with nothing but Python and git:

    python3 tool/check_docs.py          # Links inside the repository. GitHub runs this for every change.
    python3 tool/check_docs.py --web    # Asks every website as well. That takes a minute.

It looks at every Markdown file and checks that

  * each link to a file or a picture leads to one that is in the repository,
  * each link to a heading, such as phones.md#android, leads to a heading,
  * each path in `backticks`, such as `lib/core/brand.dart`, is still there,
  * each picture has words for people who cannot see it.
"""

import re
import subprocess
import sys
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from functools import lru_cache
from pathlib import Path
from urllib.parse import unquote

ROOT = Path(__file__).resolve().parent.parent
HOME = "https://github.com/jyflix/medicine-app"

FENCE = re.compile(r"^ {0,3}(```+|~~~+).*?^ {0,3}\1[`~]*\s*$", re.M | re.S)
CODE = re.compile(r"(`+)(.+?)\1", re.S)
COMMENT = re.compile(r"<!--.*?-->", re.S)

# [words](target), ![words](target) and [name]: target, with or without a "title" behind the target.
INLINE = re.compile(r"(!?)\[((?:[^\[\]]|\[[^\]]*\])*)\]\(\s*<?([^\s)>]+)>?(?:\s+\"[^\"]*\")?\s*\)")
NAMED = re.compile(r"^ {0,3}\[[^\]]+\]:\s*<?([^\s>]+)>?", re.M)
TAG = re.compile(r"<(img|a|source|video)\b([^>]*)>", re.I | re.S)
ATTRIBUTE = re.compile(r"([a-z]+)\s*=\s*\"([^\"]*)\"", re.I)

# Links into this repository on GitHub are checked like links to files.
ON_GITHUB = re.compile(re.escape(HOME) + r"/(?:blob|tree|raw)/main/([^#?\s]+)")
WORKFLOW = re.compile(re.escape(HOME) + r"/actions/workflows/([\w.-]+\.yml)")

# What a path in backticks has to begin with to be taken for a file of the repository.
FOLDERS = (
    ".github/", "android/", "assets/", "docs/", "integration_test/", "ios/", "lib/", "licenses/",
    "packages/", "server/", "test/", "test_driver/", "tool/",
)


def git(*args):
    return subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True, check=False)


@lru_cache(maxsize=None)
def files():
    """Everything that is in the repository or about to be: what git ignores is not."""
    names = git("ls-files", "-z", "--cached", "--others", "--exclude-standard").stdout.split("\0")
    return {name for name in names if name and (ROOT / name).exists()}


def is_there(path):
    """Whether [path] is a file or a folder of the repository. A star stands for any name."""
    path = path.rstrip("/")
    if path in ("", "."):
        return True
    if "*" in path:
        return any(Path(f).match(path) for f in files())
    return path in files() or any(f.startswith(path + "/") for f in files())


def is_made(path):
    """Whether git ignores [path], so that it only exists after a build or on one computer."""
    return git("check-ignore", "-q", path).returncode == 0


@lru_cache(maxsize=None)
def headings(path):
    """The names under which GitHub offers the headings of a document."""
    text = FENCE.sub("", (ROOT / path).read_text(encoding="utf-8"))
    names, seen = set(), {}
    for line in re.findall(r"^ {0,3}#{1,6}\s+(.+?)\s*#*\s*$", text, re.M):
        words = re.sub(r"!?\[([^\]]*)\]\([^)]*\)", r"\1", line)
        words = re.sub(r"[`*]|<[^>]+>", "", words)
        name = re.sub(r"[^\w\- ]", "", words.strip().lower()).replace(" ", "-")
        count = seen.get(name, 0)
        seen[name] = count + 1
        names.add(f"{name}-{count}" if count else name)
    names.update(re.findall(r"<a\s+(?:id|name)=\"([^\"]+)\"", text))
    return names


def from_here(document, target):
    """The path from the root of the repository that [target] in [document] leads to."""
    base = ROOT if target.startswith("/") else (ROOT / document).parent
    full = (base / unquote(target).lstrip("/")).resolve()
    return full.relative_to(ROOT).as_posix() if full.is_relative_to(ROOT) else None


def look_at(document, web):
    """What is wrong in one document. Adds its links to other websites to [web]."""
    text = (ROOT / document).read_text(encoding="utf-8")
    # Blank out code, but keep the lines so that their numbers still fit.
    blank = lambda m: re.sub(r"[^\n]", " ", m[0])
    no_fences = FENCE.sub(blank, COMMENT.sub(blank, text))
    plain = CODE.sub(blank, no_fences)
    wrong = []

    def say(at, words):
        wrong.append((text.count("\n", 0, at) + 1, words))

    def follow(target, at):
        if at_home := ON_GITHUB.match(target):
            if not is_there(unquote(at_home[1])):
                say(at, f"{target} leads to nothing")
            return
        if workflow := WORKFLOW.match(target):
            if not is_there(f".github/workflows/{workflow[1]}"):
                say(at, f"there is no workflow {workflow[1]}")
            return
        if re.match(r"[a-z][a-z0-9+.-]*:", target, re.I):
            if target.startswith("http"):
                web.setdefault(target.split("#")[0], f"{document}:{text.count(chr(10), 0, at) + 1}")
            return
        path, _, name = target.partition("#")
        goal = document if not path else from_here(document, path)
        # Pages of GitHub itself, such as ../../releases, are above the repository.
        if goal is None:
            return
        if not is_there(goal):
            say(at, f"{target} leads to nothing")
        elif name and goal.endswith(".md") and unquote(name).lower() not in headings(goal):
            say(at, f"{target}: there is no such heading")

    for link in INLINE.finditer(plain):
        # The words of a link can hold a picture with a target of its own.
        for inner in INLINE.finditer(link[2] if not link[1] else ""):
            follow(inner[3], link.start())
            if not inner[2].strip():
                say(link.start(), f"the picture {inner[3]} has no words")
        follow(link[3], link.start())
        if link[1] and not link[2].strip():
            say(link.start(), f"the picture {link[3]} has no words")
    for link in NAMED.finditer(plain):
        follow(link[1], link.start())
    for tag in TAG.finditer(plain):
        has = {k.lower(): v for k, v in ATTRIBUTE.findall(tag[2])}
        for key in ("src", "href", "srcset", "poster"):
            for part in filter(None, (p.strip().split(" ")[0] for p in has.get(key, "").split(","))):
                follow(part, tag.start())
        if tag[1].lower() == "img" and "alt" not in has:
            say(tag.start(), f"the picture {has.get('src')} has no words")

    for span in CODE.finditer(no_fences):
        path = span[2].strip()
        if not re.fullmatch(r"[\w.*/-]+", path) or "/" not in path:
            continue
        near = from_here(document, path)
        if path.startswith(FOLDERS):
            if not (is_there(path) or is_made(path) or (near and is_there(near))):
                say(span.start(), f"`{path}` is not there any more")
    return wrong


def ask(url):
    """What a website answers, or None when the page is there."""
    request = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 (link check)"})
    try:
        with urllib.request.urlopen(request, timeout=30):
            return None
    except urllib.error.HTTPError as e:
        # These say that they do not like to be asked by a program, not that the page is gone.
        return None if e.code in (401, 403, 405, 429, 999) else f"answers {e.code}"
    except Exception as e:  # pylint: disable=broad-except
        return f"does not answer ({type(e).__name__})"


def main():
    documents = sorted(f for f in files() if f.endswith(".md"))
    web, count = {}, 0
    for document in documents:
        for line, words in look_at(document, web):
            print(f"{document}:{line}: {words}")
            count += 1
    if "--web" in sys.argv[1:]:
        with ThreadPoolExecutor(8) as pool:
            for (url, where), answer in zip(web.items(), pool.map(ask, web)):
                if answer:
                    print(f"{where}: {url} {answer}")
                    count += 1
    if count:
        sys.exit(f"{count} to put right.")
    print(f"{len(documents)} documents are fine.")


if __name__ == "__main__":
    main()
