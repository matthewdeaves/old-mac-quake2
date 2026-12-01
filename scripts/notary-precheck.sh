#!/bin/bash
# notary-precheck.sh - pre-submission notarisation gate (old-mac-build-host docs/notarization.md).
# Shim: fetch the shared script's sibling files into the same pinned cache, then run it.
here="$(cd "$(dirname "$0")" && pwd)"
for f in notary-precheck.py notary-precheck-sdk.tsv notary-precheck-compat.tsv; do
	"$here/shared.sh" --resolve "$f" >/dev/null || exit 2
done
exec "$here/shared.sh" notary-precheck.sh "$@"
