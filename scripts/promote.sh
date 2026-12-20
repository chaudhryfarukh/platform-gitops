#!/usr/bin/env bash
# Copy the ledgerflow image that one environment runs into another.
#
#   scripts/promote.sh [from] [to]      default: staging prod
#
# Only promotes by digest: a tag can be re-pushed, a digest cannot, so prod
# runs exactly the bytes that staging ran.
set -euo pipefail

from=${1:-staging}
to=${2:-prod}
root=$(cd "$(dirname "$0")/.." && pwd)
src="$root/gitops/envs/$from/ledgerflow.yaml"
dst="$root/gitops/envs/$to/ledgerflow.yaml"

for f in "$src" "$dst"; do
  [[ -f $f ]] || { echo "missing $f" >&2; exit 1; }
done

field() { sed -n -E "s/^  $1: \"(.*)\"$/\1/p" "$2"; }

tag=$(field tag "$src")
digest=$(field digest "$src")

if [[ -z $tag ]]; then
  echo "$src: no image.tag" >&2
  exit 1
fi
if [[ ! $digest =~ ^sha256:[a-f0-9]{64}$ ]]; then
  echo "$src: image.digest is missing or malformed; refusing to promote a mutable tag" >&2
  exit 1
fi

if [[ $(field digest "$dst") == "$digest" ]]; then
  echo "$to already runs $tag ($digest)"
  exit 0
fi

sed -i.bak -E \
  -e "s|^  tag: \".*\"$|  tag: \"$tag\"|" \
  -e "s|^  digest: \".*\"$|  digest: \"$digest\"|" \
  "$dst"
rm -f "$dst.bak"

echo "promoted ledgerflow $tag ($digest) from $from to $to"
