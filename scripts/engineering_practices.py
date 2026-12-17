"""Fistron's engineering practices in every repository's AGENTS.md, from one source.

The source is ``docs/kb/engineering-practices.md`` of the knowledge base (the section
"Engineering practices"). Each repository's ``AGENTS.md`` carries a copy between two marker
lines; the first carries the SHA-256 of the copied text.

    python scripts/engineering_practices.py check [AGENTS.md]
        The copy's text matches its fingerprint (and the source, where the source is in
        this repository). Each repository's CI runs it: a copy is never edited by hand.
    python scripts/engineering_practices.py sync <checkout> ... [--open-pr --subject "..."]
        Writes the copy and this script into each checkout; with --open-pr commits them on
        a branch and opens a pull request with the caller's own access (git and gh).
    python scripts/engineering_practices.py source-changed <base> <head>
        Says, as a warning of the pull request, that the copies must be synchronised when
        the source changed between two commits. It reads this repository only.

Standard library only: the same file runs in every repository."""

from __future__ import annotations

import argparse
import hashlib
import re
import shutil
import subprocess
import sys
from collections.abc import Sequence
from pathlib import Path

SOURCE = "docs/kb/engineering-practices.md"
HEADING = "## Engineering practices"
BEGIN = re.compile(r"^<!-- engineering-practices:begin sha256=([0-9a-f]{64}) .*-->$", re.MULTILINE)
END = "<!-- engineering-practices:end -->"
NOTE = "copied from Fistron's knowledge base: change it there and run its sync, never here"
SCRIPT = "scripts/engineering_practices.py"
BRANCH = "chore/engineering-practices"


class Problem(Exception):
    """Why a copy is not in step, in words for the CI's log."""


def fingerprint(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def section(source: str) -> str:
    """The source's section: from its heading to the end, without trailing blank lines."""
    start = source.find(HEADING)
    if start < 0:
        raise Problem(f"the source has no section {HEADING!r}")
    return source[start:].rstrip() + "\n"


def marked(text: str) -> str:
    """The section as a copy: between its markers, the first with its fingerprint."""
    return f"<!-- engineering-practices:begin sha256={fingerprint(text)} {NOTE} -->\n{text}{END}\n"


def copy_of(agents: str) -> tuple[str, str]:
    """The copy in an AGENTS.md: the fingerprint its marker carries, and its text."""
    begin = BEGIN.search(agents)
    end = agents.find(END, begin.end()) if begin else -1
    if begin is None or end < 0:
        raise Problem("AGENTS.md has no copy of the engineering practices between its markers")
    return begin.group(1), agents[begin.end() + 1 : end]


def checked(agents: str, source: str | None) -> None:
    """Raises ``Problem`` when the copy was edited, or is behind a source that is here."""
    carried, text = copy_of(agents)
    if fingerprint(text) != carried:
        raise Problem(
            "the copy of the engineering practices was edited here: change the source in the "
            "knowledge base and run its sync"
        )
    if source is not None and text != section(source):
        raise Problem(f"the copy is behind {SOURCE}: run {SCRIPT} sync .")


def _without_old(agents: str) -> tuple[str, int]:
    """An AGENTS.md without its copy or its hand-written section, and where that was."""
    begin = BEGIN.search(agents)
    if begin:
        end = agents.find(END, begin.end()) + len(END) + 1
        return agents[: begin.start()] + agents[end:], begin.start()
    start = agents.find(HEADING)
    if start < 0:
        return agents, -1
    following = re.search(r"^## ", agents[start + len(HEADING) :], re.MULTILINE)
    end = start + len(HEADING) + following.start() if following else len(agents)
    return agents[:start] + agents[end:], start


def with_copy(agents: str, text: str) -> str:
    """An AGENTS.md with the copy: where its copy or its own section was, else before its
    section Tests, else at its end."""
    rest, at = _without_old(agents)
    if at < 0:
        tests = re.search(r"^## Tests$", rest, re.MULTILINE)
        at = tests.start() if tests else len(rest)
    before, after = rest[:at].rstrip("\n"), rest[at:].lstrip("\n")
    joined = f"{before}\n\n{marked(text)}"
    return f"{joined}\n{after}" if after else joined


def _read(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def check(agents: Path) -> int:
    source = Path(SOURCE)
    try:
        checked(_read(agents), _read(source) if source.is_file() else None)
    except Problem as exc:
        print(f"::error file={agents}::{exc}")
        return 1
    print(f"{agents}: the engineering practices are a copy in step")
    return 0


def _git(checkout: Path, *asked: str) -> None:
    subprocess.run(["git", "-C", str(checkout), *asked], check=True)


def _open_pr(checkout: Path, subject: str) -> None:
    """The change of one checkout as a pull request, with the caller's own access."""
    _git(checkout, "switch", "-c", BRANCH)
    _git(checkout, "add", "AGENTS.md", SCRIPT)
    _git(checkout, "commit", "-m", subject)
    _git(checkout, "push", "-u", "origin", BRANCH)
    body = "The engineering practices as the knowledge base says them; its sync wrote this."
    subprocess.run(
        ["gh", "pr", "create", "--title", subject, "--body", body], cwd=checkout, check=True
    )


def sync(checkouts: Sequence[Path], open_pr: bool, subject: str | None) -> int:
    text = section(_read(Path(SOURCE)))
    for checkout in checkouts:
        agents = checkout / "AGENTS.md"
        before = _read(agents)
        after = with_copy(before, text)
        own = (checkout / SCRIPT).resolve() == Path(__file__).resolve()
        if after == before and (own or (checkout / SCRIPT).is_file()):
            print(f"{checkout}: in step")
            continue
        agents.write_text(after, encoding="utf-8")
        if not own:
            (checkout / SCRIPT).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(__file__, checkout / SCRIPT)
        print(f"{checkout}: written; its CI runs: python {SCRIPT} check")
        if open_pr and subject:
            _open_pr(checkout, subject)
    return 0


def source_changed(base: str, head: str) -> int:
    done = subprocess.run(
        ["git", "diff", "--name-only", f"{base}...{head}", "--", SOURCE],
        capture_output=True,
        text=True,
        check=True,
    )
    if done.stdout.strip():
        print(
            f"::warning file={SOURCE}::The engineering practices changed. After this merges, "
            f"run `python {SCRIPT} sync <checkout> ... --open-pr` for every repository, so "
            "that each AGENTS.md follows."
        )
    return 0


def main(argv: Sequence[str]) -> int:
    parser = argparse.ArgumentParser(description=(__doc__ or "").splitlines()[0])
    commands = parser.add_subparsers(dest="command", required=True)
    one = commands.add_parser("check")
    one.add_argument("agents", type=Path, nargs="?", default=Path("AGENTS.md"))
    many = commands.add_parser("sync")
    many.add_argument("checkouts", type=Path, nargs="+")
    many.add_argument("--open-pr", action="store_true")
    many.add_argument("--subject", help="the commit's subject and the pull request's title")
    changed = commands.add_parser("source-changed")
    changed.add_argument("base")
    changed.add_argument("head")
    args = parser.parse_args(argv)
    if args.command == "check":
        return check(args.agents)
    if args.command == "sync":
        if args.open_pr and not args.subject:
            parser.error("--open-pr needs --subject, by the repository's rule for subjects")
        return sync(args.checkouts, args.open_pr, args.subject)
    return source_changed(args.base, args.head)


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
