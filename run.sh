#!/usr/bin/env bash
# Fistron in a run's trusted workflow (Fistron ADR 0171): the run's licence for
# its identity token; for a failed run the failed jobs imported, every cause,
# the fixes verified and the comment; with assess-change, for a pull request's
# run its change assessed and, with review, reviewed (Fistron ADR 0170); all in
# Fistron's image. Every input comes through the environment (action.yml);
# nothing here prints a token.
#
# The image with the closed core is pulled with the run's licence (the
# founder's decision of 2026-11-28): first Fistron's open image, which anyone
# pulls, gets the licence of this run for its identity token (fistron
# ci-licence); with it the job signs in to the core's registry for this step
# alone and runs the core's image. Without a licence (a repository its owner
# holds none for, the service unreachable) the open image runs, with Rules,
# and the job's summary says why. No secret is stored anywhere.
set -euo pipefail

: "${FISTRON_IMAGE:?the image}"
: "${FISTRON_OPEN_IMAGE:?the open image}"
: "${GITHUB_WORKSPACE:?run in GitHub Actions}"
: "${RUNNER_TEMP:?run in GitHub Actions}"
work="$RUNNER_TEMP/fistron"
mkdir -p "$work"
config="$work/fistron.toml"

# an artifact's name pattern as the configuration takes it, or nothing (and why)
pattern() {
  case "$2" in
    "") ;;
    *[!A-Za-z0-9_.*-]*) echo "Fistron: $1 is not an artifact's name pattern: left out" >&2 ;;
    *) printf '%s = "%s"\n' "$1" "$2" ;;
  esac
}

# the configuration: reading the run, and writing only the fix's action and, when it
# is published, the review
{
  printf '[acquisition.github]\nbase_url = "%s"\ntoken_env = "FISTRON_GITHUB_TOKEN"\n' "$GITHUB_API_URL"
  printf 'repositories = ["%s"]\n' "$GITHUB_REPOSITORY"
  pattern coverage_artifact "${FISTRON_COVERAGE_ARTIFACT:-}"
  pattern change_artifact "${FISTRON_CHANGE_ARTIFACT:-}"
  printf '\n'
  printf '[actions.github]\nbase_url = "%s"\ntoken_env = "FISTRON_GITHUB_TOKEN"\n' "$GITHUB_API_URL"
  printf 'repositories = ["%s"]\n\n[actions.github.allow]\n"propose-code-fix" = "propose"\n' "$GITHUB_REPOSITORY"
  if [ "${FISTRON_REVIEW:-off}" = "publish" ]; then printf 'review = "propose"\n'; fi
  if [ -n "${FISTRON_MODEL_BASE_URL:-}" ]; then
    # the person's own model: the roles that call one
    printf '\n[llm]\ndefault_data_class = "confidential"\n\n[llm.endpoints.own]\n'
    printf 'base_url = "%s"\nmodel = "%s"\napi = "%s"\n' \
      "$FISTRON_MODEL_BASE_URL" "${FISTRON_MODEL_NAME:-}" "${FISTRON_MODEL_API:-chat}"
    printf 'max_data_class = "confidential"\napi_key_env = "FISTRON_LLM_API_KEY"\n\n'
    printf '[llm.roles]\nreasoner = "own"\nrepair = "own"\n'
  fi
} > "$config"

args=(--ci-output "$work/report" --repository .fistron-repository --state .fistron-ci
      --run-file "$work/fistron-run.json" --config "$config" --output "$work/ci-fix")
if [ -n "${FISTRON_VERIFY:-}" ]; then args+=(--verify "$FISTRON_VERIFY"); fi
if [ -n "${FISTRON_VERIFY_WORKFLOW:-}" ]; then
  args+=(--verify-workflow "$FISTRON_VERIFY_WORKFLOW")
fi
if [ "${FISTRON_PUBLISH:-true}" = "true" ]; then args+=(--publish); fi
if [ "${FISTRON_RULES:-false}" = "true" ]; then args+=(--rules); fi
if [ -n "${FISTRON_DAILY_CAP_EUR:-}" ]; then args+=(--daily-cap-eur "$FISTRON_DAILY_CAP_EUR"); fi
if [ -n "${FISTRON_MONTHLY_CAP_EUR:-}" ]; then args+=(--monthly-cap-eur "$FISTRON_MONTHLY_CAP_EUR"); fi

# the names only: docker reads the values from this step's environment
envs=(GITHUB_ACTIONS GITHUB_API_URL GITHUB_SERVER_URL GITHUB_REPOSITORY GITHUB_SHA
      GITHUB_RUN_ID GITHUB_RUN_ATTEMPT GITHUB_WORKFLOW_REF GITHUB_EVENT_PATH GITHUB_EVENT_NAME GITHUB_STEP_SUMMARY RUNNER_TEMP
      ACTIONS_ID_TOKEN_REQUEST_URL ACTIONS_ID_TOKEN_REQUEST_TOKEN
      FISTRON_GITHUB_TOKEN FISTRON_LLM_API_KEY FISTRON_CP_URL FISTRON_RUN_ID
      FISTRON_HEAD_BRANCH FISTRON_LICENCE_TOKEN FISTRON_CP_TOKEN
      FISTRON_VERIFY_BRANCH_PREFIXES FISTRON_PUBLISH
      FISTRON_ANALYSE FISTRON_ASSESS_CHANGE FISTRON_REVIEW FISTRON_RULES
      FISTRON_RUN_EVENT FISTRON_RUN_CONCLUSION FISTRON_HEAD_REPOSITORY)
docker_env=()
for name in "${envs[@]}"; do docker_env+=(-e "$name"); done

# the run's licence, in the open image; its lines never in the log, the file only
# the runner's user reads, and both gone when the step ends
licence="$work/licence.env"
export DOCKER_CONFIG="$work/docker"   # the registry's sign-in, for this step alone
trap 'rm -rf -- "${DOCKER_CONFIG:?}" "${licence:?}"' EXIT
( umask 077; mkdir -p "$DOCKER_CONFIG"; : > "$licence" )
docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp "${docker_env[@]}" \
  -v "$RUNNER_TEMP:$RUNNER_TEMP" --entrypoint fistron "$FISTRON_OPEN_IMAGE" \
  ci-licence --export --run-file "$work/fistron-run.json" > "$licence" || true
FISTRON_LICENCE_TOKEN=""
FISTRON_CP_TOKEN=""
while IFS= read -r line; do
  case "$line" in
    "export FISTRON_LICENCE_TOKEN="*) FISTRON_LICENCE_TOKEN="${line#*=}" ;;
    "export FISTRON_CP_TOKEN="*) FISTRON_CP_TOKEN="${line#*=}" ;;
  esac
done < "$licence"
# shlex.quote's quotes, when it added them (a token is base64url and dots)
FISTRON_LICENCE_TOKEN="${FISTRON_LICENCE_TOKEN#\'}"; FISTRON_LICENCE_TOKEN="${FISTRON_LICENCE_TOKEN%\'}"
FISTRON_CP_TOKEN="${FISTRON_CP_TOKEN#\'}"; FISTRON_CP_TOKEN="${FISTRON_CP_TOKEN%\'}"
export FISTRON_LICENCE_TOKEN FISTRON_CP_TOKEN
image="$FISTRON_OPEN_IMAGE"
if [ -n "$FISTRON_LICENCE_TOKEN" ]; then
  echo "::add-mask::$FISTRON_LICENCE_TOKEN"
  if [ -n "$FISTRON_CP_TOKEN" ]; then echo "::add-mask::$FISTRON_CP_TOKEN"; fi
  registry="${FISTRON_IMAGE%%/*}"
  if printf '%s' "$FISTRON_LICENCE_TOKEN" \
      | docker login "$registry" --username licence --password-stdin > /dev/null 2>&1; then
    image="$FISTRON_IMAGE"
  else
    echo "Fistron: $registry did not take this run's licence: the open image runs, with Rules" >&2
  fi
fi

# inside: the run, with the licence the open image got (in this step's
# environment, by its name); Fistron never fails the build, so neither does
# this step
cat > "$work/inside.sh" <<'INSIDE'
set -uo pipefail
work="$1"
shift
verification=false
case "${FISTRON_HEAD_BRANCH:-}" in
  fistron/verify/*) verification=true ;;
esac
if [ "${FISTRON_RUN_EVENT:-}" = workflow_dispatch ]; then
  while IFS=' 	' read -r prefix; do
    prefix="${prefix%$'\r'}"
    case "$prefix" in
      */|\*)
        if [[ -n "${FISTRON_HEAD_BRANCH:-}" && ( "$prefix" == '*' || "$FISTRON_HEAD_BRANCH" == "$prefix"* ) && "$verification" != true ]]; then
          fistron ci-fix "$@" --verification-event-only
          code=$?
          case "$code" in
            0) exit 0 ;;
            3) break ;; # an ordinary branch in the same directory
            *) echo "Fistron: could not handle the verification event (exit $code)." >&2; exit "$code" ;;
          esac
        fi
        ;;
    esac
  done <<< "${FISTRON_VERIFY_BRANCH_PREFIXES:-}"
fi
if [ "$verification" = true ]; then
  if [ "${FISTRON_PUBLISH:-true}" = true ]; then
    fistron ci-fix "$@" || true
  else
    echo "Fistron: publish is disabled; the verification verdict was not published."
  fi
  exit 0
fi
# a failed run: every cause of its failed jobs and their fixes
if [ "${FISTRON_ANALYSE:-true}" = "true" ] && [ "${FISTRON_RUN_CONCLUSION:-failure}" = "failure" ]; then
  fistron ci --config "$work/fistron.toml" --output "$work/report" --run "$FISTRON_RUN_ID" || true
  fistron ci-fix "$@" || true
fi
# a pull request's run of this repository's own branches: its change, and its review
if [ "${FISTRON_ASSESS_CHANGE:-false}" = "true" ] && [ "${FISTRON_RUN_EVENT:-}" = "pull_request" ] \
    && [ "${FISTRON_RUN_CONCLUSION:-}" != "cancelled" ] \
    && [ "${FISTRON_HEAD_REPOSITORY:-}" = "$GITHUB_REPOSITORY" ]; then
  reasoner=auto
  if [ "${FISTRON_RULES:-false}" = "true" ]; then reasoner=rules; fi
  change="$work/change"
  fistron ci --assessment change --config "$work/fistron.toml" --output "$change" \
    --run "$FISTRON_RUN_ID" --reasoner "$reasoner" || true
  pr="$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1])).get("change") or "")' \
    "$change/summary.json" 2>/dev/null || true)"
  if [ "${FISTRON_REVIEW:-off}" != "off" ] && [ -n "$pr" ]; then
    fistron review request "$GITHUB_SERVER_URL/$GITHUB_REPOSITORY/pull/$pr" \
      --config "$work/fistron.toml" --reasoner "$reasoner" --no-ai-review \
      --output "$change/reviews" || echo "Fistron: the review failed" >&2
    if [ "$FISTRON_REVIEW" = "publish" ]; then
      for record in "$change"/reviews/*/pr-review.json; do
        [ -f "$record" ] || continue
        fistron review publish --record "$record" --config "$work/fistron.toml" \
          || echo "Fistron: the review was not published" >&2
      done
    fi
  fi
  # the job's summary: the assessment's report, the review folded
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ] && [ -f "$change/reports/change/report.md" ]; then
    {
      echo "## Fistron: the change of pull request #${pr:-?}"
      echo
      cat "$change/reports/change/report.md"
      for review in "$change"/reviews/*/review.md; do
        [ -f "$review" ] || continue
        echo
        echo "<details><summary>Fistron's review of the pull request</summary>"
        echo
        cat "$review"
        echo
        echo "</details>"
      done
    } >> "$GITHUB_STEP_SUMMARY"
  fi
fi
INSIDE

docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp "${docker_env[@]}" \
  -v "$GITHUB_WORKSPACE:$GITHUB_WORKSPACE" -v "$RUNNER_TEMP:$RUNNER_TEMP" \
  -w "$GITHUB_WORKSPACE" --entrypoint bash "$image" \
  "$work/inside.sh" "$work" "${args[@]}"
