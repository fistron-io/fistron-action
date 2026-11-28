#!/usr/bin/env bash
# Fistron in a failed run's trusted workflow (Fistron ADR 0171): the run's
# licence for its identity token, the failed jobs imported, every cause, the
# fixes verified and the comment, all in Fistron's image. Every input comes
# through the environment (action.yml); nothing here prints a token.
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

# the configuration: reading the run, and writing only the fix's action
{
  printf '[acquisition.github]\nbase_url = "%s"\ntoken_env = "FISTRON_GITHUB_TOKEN"\n' "$GITHUB_API_URL"
  printf 'repositories = ["%s"]\n\n' "$GITHUB_REPOSITORY"
  printf '[actions.github]\nbase_url = "%s"\ntoken_env = "FISTRON_GITHUB_TOKEN"\n' "$GITHUB_API_URL"
  printf 'repositories = ["%s"]\n\n[actions.github.allow]\n"propose-code-fix" = "propose"\n' "$GITHUB_REPOSITORY"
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
envs=(GITHUB_ACTIONS GITHUB_API_URL GITHUB_REPOSITORY GITHUB_SHA GITHUB_RUN_ID
      GITHUB_EVENT_PATH GITHUB_EVENT_NAME GITHUB_STEP_SUMMARY RUNNER_TEMP
      ACTIONS_ID_TOKEN_REQUEST_URL ACTIONS_ID_TOKEN_REQUEST_TOKEN
      FISTRON_GITHUB_TOKEN FISTRON_LLM_API_KEY FISTRON_CP_URL FISTRON_RUN_ID
      FISTRON_HEAD_BRANCH FISTRON_LICENCE_TOKEN FISTRON_CP_TOKEN)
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
case "${FISTRON_HEAD_BRANCH:-}" in
  fistron/verify/*)
    # the run of a fix's verification ended: its verdict, no analysis, no model
    fistron ci-fix "$@" || true
    exit 0
    ;;
esac
fistron ci --config "$work/fistron.toml" --output "$work/report" --run "$FISTRON_RUN_ID" || true
fistron ci-fix "$@" || true
INSIDE

docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp "${docker_env[@]}" \
  -v "$GITHUB_WORKSPACE:$GITHUB_WORKSPACE" -v "$RUNNER_TEMP:$RUNNER_TEMP" \
  -w "$GITHUB_WORKSPACE" --entrypoint bash "$image" \
  "$work/inside.sh" "$work" "${args[@]}"
