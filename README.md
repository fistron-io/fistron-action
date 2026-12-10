# Fistron for GitHub Actions

When your CI fails, Fistron finds every cause of each failed job, writes the
fix, verifies it in the same run and puts it on your pull request: a fix
within the lines you changed as a **suggested change** you apply with one
click, anything larger as a **pull request of its own**. Nothing is merged
by Fistron, and there is no secret to set.

```yaml
# .github/workflows/fistron.yml
name: Fistron
on:
  workflow_run:
    workflows: [ci]          # your CI workflow's name
    types: [completed]
permissions:
  contents: read
jobs:
  fistron:
    if: >-
      github.event.workflow_run.conclusion == 'failure' ||
      startsWith(github.event.workflow_run.head_branch, 'fistron/verify/')
    runs-on: ubuntu-24.04
    permissions:
      actions: write
      contents: write
      pull-requests: write
      id-token: write
    steps:
      - uses: fistron-io/fistron-action@<commit>  # v1
        with:
          verify: pip install -q -e '.[test]' && python -m pytest -q {tests}
```

## What it does

1. **The licence of this run, no secret:** the job's identity token
   (`id-token: write`, audience `fistron`) goes to `account.fistron.io`,
   which answers with a licence valid an hour, in this run only, when the
   repository is your own and you hold an Individual licence; with
   `control-plane-url`, to your organisation's control plane (Team and
   above). Fistron's open image asks for it; with it the job signs in to
   `registry.fistron.io` for this step alone and runs the image with the
   closed core. Without one the open image runs, with Rules, and the job's
   summary says why.
2. **Every cause** of each failed job (`fistron ci`, then `fistron ci-fix`).
3. **The fix:** a test that fails by its own fault is repaired; a cause in
   the code is fixed in the files it cites, never a test. Each is verified by
   `verify` in a temporary copy of your checkout (a repaired test: 3 runs),
   or, for any language, by your own CI (`verify-workflow`): the fix on a
   branch `fistron/verify/...`, your CI started there, and the fix offered
   when it passes. Only a fix that passes is offered.
4. **The comment:** the causes, each fix and how it was verified, and what
   the model used today and this month; "Analysed by Fistron".

## The change and its review

With `assess-change: "true"` the same workflow assesses each pull request's
change after its CI, whatever the run concluded but cancelled: its test plan
and its checks, in the job's summary; with the closed core, its risk. With
`review: review` Fistron also reviews the pull request by your team's rules
(findings on the changed lines, in the summary); with `review: publish` it
posts the review on the pull request, never an approval. A fork's pull
request is not assessed: the workflow has your repository's token. The job
needs to run for those runs too:

```yaml
    if: >-
      github.event.workflow_run.conclusion == 'failure' ||
      startsWith(github.event.workflow_run.head_branch, 'fistron/verify/') ||
      (github.event.workflow_run.event == 'pull_request' &&
       github.event.workflow_run.conclusion != 'cancelled' &&
       github.event.workflow_run.head_repository.full_name == github.repository)
    # ...
      - uses: fistron-io/fistron-action@<commit>  # v1
        with:
          assess-change: "true"
          review: review
```

`analyse: "false"` leaves the failed runs' causes out: only the change.

## Set it up, and see what a run did

```bash
fistron ci-setup     # writes this workflow for your repository, as a pull request
fistron ci-status    # the last run: its licence, the failed jobs, the fixes, the model's use
```

Each run keeps what it got and did as the artifact `fistron`: its status
(`ci-fix/status.json`), the comment, for each failed job its causes and its
analysis with their summary (which Fistron's delivery baseline reads), and the
change's assessment and review. `fistron ci-status` reads it, and so does the agent of your
Fistron project (**Fistron's runs in your CI** on the project's page): it
reads the artifact with its own token, so your CI needs no token of the
control plane and no way in to it.

The artifact holds no log, licence or token. In a public repository anyone
who can read the repository can download it, as they can read its logs: the
analysis quotes the job's log where it found the cause.

For a custom verification name, install a release of the action and its
images that supports `verify-branch-prefixes`. Repository settings can
prepare the workflow change as a draft. The callback and the action input
both need to admit the branch. Keep the earlier entries for work in progress.

The callback reads the tested commit, then checks the creating workflow's
run, attempt and uploaded `fistron` artifact. The record must show a
submitted dispatch for this repository, workflow, branch and SHA. A run
on another branch in the same directory follows the usual CI path.
When a record is still being uploaded the callback waits up to two minutes.
If the record is unavailable, the summary explains which run to inspect.
A custom branch stays in the repository after its verdict.

## Your credit does not burn

- The same failure again is answered from what was concluded, no model call.
- A day's cap for the repository and a month's share for CI (your licence's,
  or `daily-cap-eur`, `monthly-cap-eur`); at a cap, Rules — Deterministic,
  and the comment says so.
- The state is kept in the repository's Actions cache, nowhere else.

## Your own model

```yaml
        with:
          model-base-url: https://api.example.test/v1
          model-name: a-model
          model-api-key: ${{ secrets.FISTRON_LLM_API_KEY }}
```

The one secret there is, by your choice; the same caps count its prices.

## Pull requests from forks

The workflow runs in your repository's trusted context after the fork's CI.
The fork's code is never run there: its causes are given, no fix is
verified or offered.

## Inputs

| Input | Default | |
|---|---|---|
| `analyse` | `true` | a failed run's causes and their fixes; `false`: not |
| `assess-change` | `false` | `true`: each pull request's change assessed after its CI |
| `review` | `off` | with `assess-change`: `review`, the review by your team's rules in the summary; `publish`, also on the pull request |
| `coverage-artifact`, `change-artifact` | | with `assess-change`: the pull request's run's artifacts with its coverage, or with its evidence (fix verification, dependency check, SARIF), by a name pattern |
| `verify` | | the command that runs the failed tests in Fistron's image, `{tests}` being them |
| `verify-workflow` | | your CI's workflow file: it verifies each fix on a branch of its own (needs `workflow_dispatch:` and `actions: write`) |
| `verify-branch-prefixes` | | additional verification directories, one per line. Use `*` to check dispatched runs for ticket-first names. Each custom branch needs its creating run's record. |
| `publish` | `true` | the comment, suggestions and pull requests; `false`: the job summary only |
| `rules` | `false` | `true`: no model, whatever your licence includes: the causes by Rules, no fix written |
| `image` | this release's, by digest | Fistron's image with its closed core, pulled with the run's licence |
| `open-image` | this release's, by digest | Fistron's open image: it gets the run's licence first, and runs with Rules without one |
| `daily-cap-eur`, `monthly-cap-eur` | your licence's | the model's caps in this repository's CI |
| `control-plane-url` | | Team and above: your organisation's control plane |
| `model-base-url`, `model-name`, `model-api`, `model-api-key` | | your own model |

## Releasing

After a release of Fistron and its core, both images of that release by
digest: `scripts/pin-images.sh <open image>@sha256:<digest> <core
image>@sha256:<digest>`, a pull request, then the tag `vX.Y.Z`:
[the release workflow](.github/workflows/release.yml) refuses the zeros and
an image not signed by its repository's image workflow (keyless, as
Fistron's installer checks it), makes the release and moves `vX` to it. It
reads the registry with the environment `release`'s secrets
`FISTRON_REGISTRY_USERNAME` and `FISTRON_REGISTRY_TOKEN`: a robot account
that may only pull `fistron` and `fistron-core`.

## Documentation

The guide's [Fistron in your CI](https://docs.fistron.io/use-fistron-in-your-ci/)
sets it up step by step, on GitHub Actions and on the other CI systems
Fistron reads; what changed in each release is in its release notes on
docs.fistron.io.

## Licence

Apache-2.0 ([LICENSE](LICENSE)). Fistron's closed core in the image is
licensed separately.

## Report a problem

A vulnerability: security@fistron.io, never a public issue. Anything else:
an issue in this repository, or `fistron report-problem`.
