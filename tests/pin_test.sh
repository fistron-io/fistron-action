#!/usr/bin/env bash
# scripts/pin-images.sh on a copy of action.yml: the two defaults by digest,
# nothing else changed; what is not Fistron's images by digest refused.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf -- "${tmp:?}"' EXIT
mkdir -p "$tmp/scripts"
cp "$here/action.yml" "$tmp/action.yml"
cp "$here/scripts/pin-images.sh" "$tmp/scripts/"
fail() { echo "FAIL: $*" >&2; exit 1; }
a="$(printf 'a%.0s' {1..64})"
b="$(printf 'b%.0s' {1..64})"
open="registry.fistron.io/fistron@sha256:$a"
core="registry.fistron.io/fistron-core@sha256:$b"

bash "$tmp/scripts/pin-images.sh" "$open" "$core" > /dev/null
grep -qx "    default: $open" "$tmp/action.yml" || fail "the open image"
grep -qx "    default: $core" "$tmp/action.yml" || fail "the core's image"
changed="$(diff "$here/action.yml" "$tmp/action.yml" | grep -c '^[<>]' || true)"
[ "$changed" = 4 ] || fail "more than the two defaults changed ($changed lines)"

refused() { if bash "$tmp/scripts/pin-images.sh" "$@" 2> /dev/null; then fail "taken: $*"; fi; }
refused "registry.fistron.io/fistron:0.4.0" "$core"
refused "$core" "$open"
refused "registry.fistron.io/fistron@sha256:$(printf '0%.0s' {1..64})" "$core"
refused "$open"
echo "pin-images.sh: all checks passed"
