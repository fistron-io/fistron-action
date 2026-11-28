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
[ ! -e "$tmp/temp/fistron/docker" ] && [ ! -e "$tmp/temp/fistron/licence.env" ] \
  || fail "the sign-in or the licence left after the step"
if grep -q 'ci-licence' "$tmp/temp/fistron/inside.sh"; then fail "a second licence inside"; fi

# the registry refuses it: the open image runs, and says why
run FAKE_LICENCE=v4.public.run-licence FAKE_LOGIN=refused
grep -qx -- 'registry.fistron.io/fistron@sha256:def' "$tmp/args" || fail "refused: the open image"
grep -q 'did not take this run' "$tmp/err" || fail "refused, and not said"
echo "run.sh: all checks passed"
