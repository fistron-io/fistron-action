#!/usr/bin/env bash
# run.sh with a fake docker: the configuration it writes, the names it passes
# (never a value), the inputs it turns into options, and the image it runs:
# the core's with the run's licence, the open one without.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf -- "${tmp:?}"' EXIT
mkdir -p "$tmp/bin" "$tmp/workspace" "$tmp/temp"
# each call apart: the open image's ci-licence answers with FAKE_LICENCE, a sign-in
# reads its password from standard input and succeeds unless FAKE_LOGIN=refused
cat > "$tmp/bin/docker" <<'FAKE'
#!/usr/bin/env bash
n=$(( $(find "$FAKE_DOCKER_DIR" -name 'call-*' ! -name '*.*' | wc -l) + 1 ))
printf '%s\n' "$@" > "$FAKE_DOCKER_DIR/call-$n"
printf '%s\n' "${DOCKER_CONFIG:-}" > "$FAKE_DOCKER_DIR/call-$n.config"
case " $* " in
  *" ci-licence "*)
    if [ -n "${FAKE_LICENCE:-}" ]; then echo "export FISTRON_LICENCE_TOKEN=$FAKE_LICENCE"; fi ;;
  *" login "*)
    cat > "$FAKE_DOCKER_DIR/call-$n.password"
    [ "${FAKE_LOGIN:-}" != refused ] ;;
esac
FAKE
chmod +x "$tmp/bin/docker"

run() {
  rm -rf -- "${tmp:?}/calls"; mkdir "$tmp/calls"
  env -i PATH="$tmp/bin:/usr/bin:/bin" HOME="$tmp" FAKE_DOCKER_DIR="$tmp/calls" \
    GITHUB_WORKSPACE="$tmp/workspace" RUNNER_TEMP="$tmp/temp" \
    GITHUB_API_URL=https://api.github.com GITHUB_REPOSITORY=jana/shop \
    FISTRON_IMAGE=registry.fistron.io/fistron-core@sha256:abc \
    FISTRON_OPEN_IMAGE=registry.fistron.io/fistron@sha256:def \
    FISTRON_GITHUB_TOKEN=secret-token FISTRON_LLM_API_KEY=secret-key \
    "$@" bash "$here/run.sh" > "$tmp/out" 2> "$tmp/err"
  # the last call is the run; a call's arguments as lines
  last="$(find "$tmp/calls" -name 'call-*' ! -name '*.*' | sort -t- -k2 -n | tail -n 1)"
  cp "$last" "$tmp/args"
}
fail() { echo "FAIL: $*" >&2; exit 1; }

run FISTRON_VERIFY='pytest {tests}' FISTRON_PUBLISH=true FISTRON_DAILY_CAP_EUR=2
args="$(cat "$tmp/args")"
config="$(cat "$tmp/temp/fistron/fistron.toml")"
grep -qx -- '--verify' <<<"$args" || fail "no --verify"
grep -qx -- 'pytest {tests}' <<<"$args" || fail "the verify command"
grep -qx -- '--publish' <<<"$args" || fail "no --publish"
grep -qx -- '--daily-cap-eur' <<<"$args" || fail "no --daily-cap-eur"
grep -qx -- 'registry.fistron.io/fistron@sha256:def' <<<"$args" || fail "without a licence, the open image"
grep -qx -- 'ACTIONS_ID_TOKEN_REQUEST_TOKEN' <<<"$args" || fail "the identity token's names"
if grep -q 'secret-token\|secret-key' <<<"$args"; then fail "a value on docker's command line"; fi
if grep -q 'secret' <<<"$config"; then fail "a value in the configuration"; fi
grep -q '"propose-code-fix" = "propose"' <<<"$config" || fail "the fix's action"
if grep -q '\[llm\]' <<<"$config"; then fail "an own model without its URL"; fi
grep -q 'fistron ci-fix "\$@"' "$tmp/temp/fistron/inside.sh" || fail "the inside script"

if grep -qx -- '--rules' <<<"$args"; then fail "--rules without the input"; fi

run FISTRON_RULES=true
grep -qx -- '--rules' "$tmp/args" || fail "no --rules"

run FISTRON_PUBLISH=false FISTRON_MODEL_BASE_URL=https://llm.example.test/v1 FISTRON_MODEL_NAME=m
args="$(cat "$tmp/args")"
config="$(cat "$tmp/temp/fistron/fistron.toml")"
if grep -qx -- '--publish' <<<"$args"; then fail "--publish when false"; fi
if grep -qx -- '--verify' <<<"$args"; then fail "--verify without a command"; fi
grep -q 'base_url = "https://llm.example.test/v1"' <<<"$config" || fail "the own model"
grep -q 'api_key_env = "FISTRON_LLM_API_KEY"' <<<"$config" || fail "the key's variable"
grep -q 'repair = "own"' <<<"$config" || fail "the role repair"
run FISTRON_VERIFY_WORKFLOW=ci.yml FISTRON_HEAD_BRANCH=fistron/verify/abc-g1
args="$(cat "$tmp/args")"
grep -qx -- '--verify-workflow' <<<"$args" || fail "no --verify-workflow"
grep -qx -- 'FISTRON_HEAD_BRANCH' <<<"$args" || fail "the head branch's name"
grep -q 'fistron/verify/\*)' "$tmp/temp/fistron/inside.sh" || fail "the verdict's branch"

# the licence first, in the open image, for this run; then the core's image signed in
# with it, for this step alone: the token never on a command line, masked in the log
run FAKE_LICENCE=v4.public.run-licence
grep -qx -- 'ci-licence' "$tmp/calls/call-1" || fail "the licence first"
grep -qx -- 'registry.fistron.io/fistron@sha256:def' "$tmp/calls/call-1" || fail "in the open image"
grep -qx -- 'login' "$tmp/calls/call-2" || fail "no sign-in"
grep -qx -- 'registry.fistron.io' "$tmp/calls/call-2" || fail "the core's registry"
[ "$(cat "$tmp/calls/call-2.password")" = v4.public.run-licence ] || fail "the licence as the password"
[ "$(cat "$tmp/calls/call-2.config")" = "$tmp/temp/fistron/docker" ] || fail "the step's own sign-in"
grep -qx -- 'registry.fistron.io/fistron-core@sha256:abc' "$tmp/args" || fail "the core's image"
grep -qx -- 'FISTRON_LICENCE_TOKEN' "$tmp/args" || fail "the licence's name"
if grep -rq 'v4.public.run-licence' "$tmp"/calls/call-[0-9] "$tmp"/calls/call-[0-9][0-9] 2>/dev/null; then
  fail "the licence on docker's command line"
fi
grep -qx '::add-mask::v4.public.run-licence' "$tmp/out" || fail "the licence not masked"
if [ -e "$tmp/temp/fistron/docker" ] || [ -e "$tmp/temp/fistron/licence.env" ]; then
  fail "the sign-in or the licence left after the step"
fi
if grep -q 'ci-licence' "$tmp/temp/fistron/inside.sh"; then fail "a second licence inside"; fi

# the registry refuses it: the open image runs, and says why
run FAKE_LICENCE=v4.public.run-licence FAKE_LOGIN=refused
grep -qx -- 'registry.fistron.io/fistron@sha256:def' "$tmp/args" || fail "refused: the open image"
grep -q 'did not take this run' "$tmp/err" || fail "refused, and not said"
# the review published: its action allowed, nothing else; the names inside, never values
run FISTRON_REVIEW=publish FISTRON_ASSESS_CHANGE=true
config="$(cat "$tmp/temp/fistron/fistron.toml")"
grep -qx 'review = "propose"' <<<"$config" || fail "the review's action"
for name in FISTRON_ASSESS_CHANGE FISTRON_REVIEW FISTRON_RUN_EVENT FISTRON_RUN_CONCLUSION \
    FISTRON_HEAD_REPOSITORY GITHUB_SERVER_URL FISTRON_RULES; do
  grep -qx -- "$name" "$tmp/args" || fail "the name $name inside"
done
run FISTRON_REVIEW=review FISTRON_COVERAGE_ARTIFACT='coverage-*' FISTRON_CHANGE_ARTIFACT='x"; y = "z'
config="$(cat "$tmp/temp/fistron/fistron.toml")"
if grep -q 'review = "propose"' <<<"$config"; then fail "a review written unasked"; fi
grep -qx 'coverage_artifact = "coverage-\*"' <<<"$config" || fail "the coverage's artifacts"
if grep -q 'change_artifact' <<<"$config"; then fail "a pattern that is not one, in the TOML"; fi
grep -q 'change_artifact is not an artifact' "$tmp/err" || fail "the pattern left out, not said"
python3 -c 'import sys, tomllib; tomllib.loads(sys.argv[1])' "$config" || fail "not TOML"

# inside the image: what runs for which run, with Fistron faked
cat > "$tmp/bin/fistron" <<'FAKE'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$FAKE_FISTRON_LOG"
if [[ " $* " == *" --verification-event-only "* ]]; then exit "${EVENT_RESULT:-0}"; fi
out=""
for ((i = 1; i <= $#; i++)); do
  if [ "${!i}" = "--output" ]; then j=$((i + 1)); out="${!j}"; fi
done
case "$1 $2" in
  "ci --assessment")
    mkdir -p "$out/reports/change"
    printf '{"change": 9}\n' > "$out/summary.json"
    printf 'The test plan of the change\n' > "$out/reports/change/report.md" ;;
  "review request")
    mkdir -p "$out/pr-9"
    printf '{}\n' > "$out/pr-9/pr-review.json"
    printf 'The findings of the review\n' > "$out/pr-9/review.md" ;;
esac
FAKE
chmod +x "$tmp/bin/fistron"
inside() {
  : > "$tmp/fistron.log"; : > "$tmp/summary.md"
  env -i PATH="$tmp/bin:/usr/bin:/bin" HOME="$tmp" FAKE_FISTRON_LOG="$tmp/fistron.log" \
    GITHUB_REPOSITORY=jana/shop GITHUB_SERVER_URL=https://github.com \
    GITHUB_STEP_SUMMARY="$tmp/summary.md" FISTRON_RUN_ID=41 "$@" \
    bash "$tmp/temp/fistron/inside.sh" "$tmp/temp/fistron" --output "$tmp/temp/fistron/ci-fix"
}
said() { cut -d' ' -f1-3 "$tmp/fistron.log" | tr '\n' ';'; }
# Inspect the actual command line in the generated image entry point.
dispatch() {
  inside FISTRON_VERIFY_BRANCH_PREFIXES="${PREFIXES:-$'experiments/\nteam/verify/'}" \
    FISTRON_HEAD_BRANCH="$1" FISTRON_RUN_EVENT="$2" FISTRON_PUBLISH="$3" \
    FISTRON_RUN_CONCLUSION="${4:-success}" EVENT_RESULT="${EVENT_RESULT:-0}"
}
dispatch team/verify/fixture workflow_dispatch true
grep -q -- '--verification-event-only' "$tmp/fistron.log" || fail "custom verification callback"
dispatch experiments/fixture workflow_dispatch false
grep -q -- '--verification-event-only' "$tmp/fistron.log" || fail "read-only verification event"
EVENT_RESULT=3 dispatch team/verify/ordinary workflow_dispatch true failure
[ "$(cut -d' ' -f1 "$tmp/fistron.log")" = $'ci-fix\nci\nci-fix' ] || fail "ordinary failed dispatch"
PREFIXES='*' dispatch 214-fixture workflow_dispatch true
grep -q -- '--verification-event-only' "$tmp/fistron.log" || fail "ticket-first verification"
dispatch fistron/verify/previous push true
[ "$(cut -d' ' -f1 "$tmp/fistron.log")" = ci-fix ] || fail "old verification branch"
dispatch experiments/fixture push true
[ ! -s "$tmp/fistron.log" ] || fail "ordinary push sent to the verdict"
inside FISTRON_RUN_EVENT=push FISTRON_RUN_CONCLUSION=failure FISTRON_ASSESS_CHANGE=true
[ "$(said)" = "ci --config $tmp/temp/fistron/fistron.toml;ci-fix --output $tmp/temp/fistron/ci-fix;" ] \
  || fail "a failed push: the causes and the fixes only ($(said))"
inside FISTRON_RUN_EVENT=pull_request FISTRON_RUN_CONCLUSION=success FISTRON_ASSESS_CHANGE=true \
  FISTRON_REVIEW=publish FISTRON_HEAD_REPOSITORY=jana/shop
[ "$(said)" = "ci --assessment change;review request https://github.com/jana/shop/pull/9;review publish --record;" ] \
  || fail "a pull request's run: the change, its review, published ($(said))"
grep -q -- '--reasoner auto' "$tmp/fistron.log" || fail "the change's model by the licence"
grep -q -- '--no-ai-review' "$tmp/fistron.log" || fail "the review by the rules"
grep -qx '## Fistron: the change of pull request #9' "$tmp/summary.md" || fail "the summary's head"
grep -qx 'The test plan of the change' "$tmp/summary.md" || fail "the summary's report"
grep -qx 'The findings of the review' "$tmp/summary.md" || fail "the summary's review"
rm -rf -- "${tmp:?}/temp/fistron/change"
inside FISTRON_RUN_EVENT=pull_request FISTRON_RUN_CONCLUSION=failure FISTRON_ASSESS_CHANGE=true \
  FISTRON_HEAD_REPOSITORY=jana/shop FISTRON_RULES=true
[ "$(cut -d' ' -f1-3 "$tmp/fistron.log" | sed -n 3p)" = "ci --assessment change" ] \
  || fail "a failed pull request's run: the causes, then the change ($(said))"
grep -q -- '--reasoner rules' "$tmp/fistron.log" || fail "rules: no model for the change"
if grep -q '^review' "$tmp/fistron.log"; then fail "a review with review off"; fi
inside FISTRON_RUN_EVENT=pull_request FISTRON_RUN_CONCLUSION=failure FISTRON_ASSESS_CHANGE=true \
  FISTRON_HEAD_REPOSITORY=fork/shop FISTRON_ANALYSE=false
[ -z "$(said)" ] || fail "a fork's run, nothing to analyse: nothing ($(said))"
inside FISTRON_RUN_EVENT=pull_request FISTRON_RUN_CONCLUSION=cancelled FISTRON_ASSESS_CHANGE=true \
  FISTRON_HEAD_REPOSITORY=jana/shop
[ -z "$(said)" ] || fail "a cancelled run: nothing ($(said))"
inside FISTRON_RUN_EVENT=pull_request FISTRON_RUN_CONCLUSION=success FISTRON_HEAD_REPOSITORY=jana/shop
[ -z "$(said)" ] || fail "assess-change off: nothing for a passed run ($(said))"
echo "run.sh: all checks passed"
