#!/usr/bin/env bash
# The images a release of the action runs, pinned by digest in action.yml's
# defaults (Fistron's release chain, after the core's release):
#
#   scripts/pin-images.sh registry.fistron.io/fistron@sha256:<64 hex> \
#                         registry.fistron.io/fistron-core@sha256:<64 hex>
#
# The first is Fistron's open image, the second the core's built on it, of
# the same release. A tag of the action is refused while either is still
# the zeros (.github/workflows/release.yml).
set -euo pipefail

usage() { sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//' >&2; exit 2; }
[ "$#" -eq 2 ] || usage
open="$1"
core="$2"
digest='@sha256:[0-9a-f]{64}$'
grep -Eq "^registry\.fistron\.io/fistron${digest}" <<<"$open" || {
  echo "pin-images: not Fistron's open image by digest: $open" >&2; exit 2; }
grep -Eq "^registry\.fistron\.io/fistron-core${digest}" <<<"$core" || {
  echo "pin-images: not the core's image by digest: $core" >&2; exit 2; }
for image in "$open" "$core"; do
  if grep -Eq '@sha256:0{64}$' <<<"$image"; then
    echo "pin-images: the zeros are no image: $image" >&2; exit 2
  fi
done

action="$(cd "$(dirname "$0")/.." && pwd)/action.yml"
tmp="$(mktemp)"
trap 'rm -f -- "${tmp:?}"' EXIT
awk -v open="$open" -v core="$core" '
  /^  image:$/ { input = "image" }
  /^  open-image:$/ { input = "open-image" }
  /^    default: registry\.fistron\.io\// && input == "image" { print "    default: " core; input = ""; next }
  /^    default: registry\.fistron\.io\// && input == "open-image" { print "    default: " open; input = ""; next }
  { print }
' "$action" > "$tmp"
cp "$tmp" "$action"
if ! grep -qx "    default: $core" "$action" || ! grep -qx "    default: $open" "$action"; then
  echo "pin-images: action.yml's defaults not found" >&2
  exit 1
fi
echo "pinned: $open and $core"
