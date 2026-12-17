# Working on fistron-action

Fistron for GitHub Actions: the composite action (`action.yml`), the script
it runs (`run.sh`) and the images it pins. The README says what it does for
a repository that uses it.

**The shared knowledge base** of all of Fistron's repositories, for people
and for AI agents (Claude, Codex or another), is in the private
fistron-control-plane repository: start at its `AGENTS.md`. It says who
decides, what is never done, how work is numbered, delivered, reviewed and
handed over, and links the checks of every repository. This file adds only
what is local here and wins where the two differ.

## Development and tests

```bash
shellcheck run.sh scripts/pin-images.sh tests/run_test.sh tests/pin_test.sh
bash tests/run_test.sh
bash tests/pin_test.sh
python3 tests/readme_check.py
python3 scripts/engineering_practices.py check
```

CI (`.github/workflows/ci.yml`) runs the same and lints the workflows.

## Local rules

- The action asks a repository for no secret and merges nothing.
- Every action and image is pinned by its digest or commit; a release pins
  the images of one Fistron release (`scripts/pin-images.sh`).
- The README's inputs are `action.yml`'s and its workflow is the
  example's: `tests/readme_check.py` fails when they differ.

<!-- engineering-practices:begin sha256=db4835ccb076185a420b7410a3a99951ee2e3ba36aa98283116751844e5cc1b2 copied from Fistron's knowledge base: change it there and run its sync, never here -->
## Engineering practices

Fistron is written by Google's engineering practices, the pack its own
review ships (`google-eng-practices@1`):

- A function does one thing and stays small enough to follow, within the
  limits of the pack's rule `complexity.functions`. Where a repository's
  CI reports the functions over them, a new function stays within them,
  and a function over them does not grow.
- A name says what the thing is. Branching stays shallow: return early.
- A shared rule lives in one place. Logic is not copied without a reason
  said beside the copy.
- No abstraction before a second use needs it.
- A comment says why, not what the code does.
- A fix comes with the regression test that fails without it.
- A refactoring changes no behaviour and no public interface, and comes
  apart from a change of behaviour.
- A change is small and can be reverted alone.
- Every change leaves the code's health as it was or better.
<!-- engineering-practices:end -->
