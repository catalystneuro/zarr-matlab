#!/usr/bin/env bash
# Set the version and today's date (UTC) in CITATION.cff.
# Adapted from update-citation/update_citation.sh in ehennestad/matbox-actions.
#
# Usage: update_citation.sh <version>, for example update_citation.sh 1.2.3
#
# The top-level version and date-released lines are replaced in place, so the
# rest of the file keeps its comments and formatting.
set -euo pipefail

version="${1:?Usage: update_citation.sh <version>}"
dateReleased=$(date -u +%Y-%m-%d)

sed -i.bak \
    -e "s/^version:.*/version: ${version}/" \
    -e "s/^date-released:.*/date-released: \"${dateReleased}\"/" \
    CITATION.cff
rm CITATION.cff.bak
echo "Set CITATION.cff to ${version} (${dateReleased})"
