"""The README says what does not age fast, and what it names exists
(Fistron's finding 131): its table of inputs is action.yml's, each default
it states the input's own; its workflow is the example's, without the
example's comments; each link to a file of the repository resolves; no
token, no date and no status in it.

Run: python3 tests/readme_check.py (it checks itself first)."""

from __future__ import annotations

import re
import sys
import tempfile
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
LINK = re.compile(r"\]\(([^)\s]+)\)")
WORKFLOW = re.compile(r"```yaml\n# \.github/workflows/fistron\.yml\n(.*?)```", re.DOTALL)
ROW = re.compile(r"^\| (`[^|]+`) \|([^|]*)\|", re.MULTILINE)
TOKEN = re.compile(r"(ghp_|github_pat_|glpat-|xox[bp]-|BEGIN [A-Z ]*PRIVATE KEY|v4\.public\.)")
AGES = re.compile(r"\*\*Status|\b20\d\d-\d\d-\d\d\b|\bin development\b", re.IGNORECASE)


def _pinned(workflow: object) -> object:
    """The workflow with each use of the action at one ref: the README's
    ``<commit>`` and the example's zeros are the same placeholder."""
    if isinstance(workflow, dict):
        return {k: _pinned(v) for k, v in workflow.items()}
    if isinstance(workflow, list):
        return [_pinned(v) for v in workflow]
    if isinstance(workflow, str) and workflow.startswith("fistron-io/fistron-action@"):
        return "fistron-io/fistron-action@<ref>"
    return workflow


def problems(root: Path) -> list[str]:
    text = (root / "README.md").read_text(encoding="utf-8")
    inputs = yaml.safe_load((root / "action.yml").read_text(encoding="utf-8"))["inputs"]
    found: list[str] = []
    listed: dict[str, str] = {}
    for names, default in ROW.findall(text.split("## Inputs", 1)[-1]):
        for name in re.findall(r"`([a-z][a-z-]*)`", names):
            listed[name] = default.strip()
    for name in sorted(set(inputs) - set(listed)):
        found.append(f"the input {name} is not in the README's table")
    for name in sorted(set(listed) - set(inputs)):
        found.append(f"the README's table names {name}, which action.yml has not")
    for name, default in listed.items():
        stated = re.fullmatch(r"`([^`]*)`", default)
        if name in inputs and stated and str(inputs[name].get("default", "")) != stated.group(1):
            found.append(f"{name}: the README says {stated.group(1)}, action.yml {inputs[name].get('default')}")
    shown = WORKFLOW.search(text)
    if shown is None:
        found.append("the README shows no workflow (# .github/workflows/fistron.yml)")
    else:
        example = yaml.safe_load((root / "examples" / "fistron.yml").read_text(encoding="utf-8"))
        expected = _pinned(example)
        jobs = expected.get("jobs", {}) if isinstance(expected, dict) else {}
        for job in jobs.values():  # the README shows the one input every run needs
            for step in job.get("steps", []):
                step["with"] = {k: v for k, v in step.get("with", {}).items() if k == "verify"}
        if _pinned(yaml.safe_load(shown.group(1))) != expected:
            found.append("the README's workflow is not the example's (examples/fistron.yml)")
    for link in LINK.findall(text):
        if re.match(r"[a-z]+:", link):
            continue
        path = (root / link.partition("#")[0]).resolve()
        if not path.exists() or root.resolve() not in (path, *path.parents):
            found.append(f"{link}: no such file of the repository")
    if TOKEN.search(text):
        found.append("a token in the README")
    if AGES.search(text):
        found.append("a date or a status in the README: it belongs to the release notes")
    return found


def _check_itself() -> None:
    """The check finds what no longer exists: an input, a link, a changed workflow."""
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        (root / "examples").mkdir()
        (root / "examples" / "fistron.yml").write_text((ROOT / "examples" / "fistron.yml").read_text())
        (root / "action.yml").write_text("inputs:\n  verify:\n    default: ''\n  gone:\n    default: x\n")
        (root / "README.md").write_text(
            "See [the notes](NOTES.md).\n```yaml\n# .github/workflows/fistron.yml\nname: Other\n```\n"
            "## Inputs\n\n| Input | Default | |\n|---|---|---|\n| `verify` | | v |\n| `old` | | o |\n"
        )
        said = problems(root)
    expected = [
        "the input gone is not in the README's table",
        "the README's table names old, which action.yml has not",
        "the README's workflow is not the example's (examples/fistron.yml)",
        "NOTES.md: no such file of the repository",
    ]
    assert said == expected, said


if __name__ == "__main__":
    _check_itself()
    found = problems(ROOT)
    for problem in found:
        print(f"README.md: {problem}", file=sys.stderr)
    sys.exit(1 if found else 0)
