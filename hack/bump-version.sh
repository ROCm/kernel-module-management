#!/usr/bin/env bash
# Update PROJECT_VERSION in Makefile to a new semver.
# Usage: hack/bump-version.sh v1.6.0
set -euo pipefail

NEW_VERSION="${1:-}"

if [[ -z "${NEW_VERSION}" ]]; then
  echo "Usage: $0 <version>  (e.g. $0 v1.6.0)" >&2
  exit 1
fi

# Normalise: add v-prefix if missing
if [[ "${NEW_VERSION}" != v* ]]; then
  NEW_VERSION="v${NEW_VERSION}"
fi

# Validate semver: vX.Y.Z
if ! [[ "${NEW_VERSION}" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Error: version must be vX.Y.Z (got '${NEW_VERSION}')" >&2
  exit 1
fi

REPO_ROOT="$(git rev-parse --show-toplevel)"
MAKEFILE="${REPO_ROOT}/Makefile"

CURRENT=$(grep -m1 'PROJECT_VERSION ?=' "${MAKEFILE}" | awk '{print $NF}')
echo "Bumping PROJECT_VERSION: ${CURRENT} → ${NEW_VERSION}"

sed -i "s|^PROJECT_VERSION ?= .*|PROJECT_VERSION ?= ${NEW_VERSION}|" "${MAKEFILE}"

echo "Done. Verify with: grep 'PROJECT_VERSION' Makefile"
echo "Changed files:"
echo "  Makefile"
