#!/bin/sh
set -eu

# Prints which of the given kernel releases still need a
# sinput-modules-<release> .deb on a GitHub Release, one per line, so the
# "targeted .debs" workflows can skip kernels the release already has
# instead of building them again. A summary goes to stderr.
#
# Usage: scripts/kernel-debs-to-build.sh KERNEL_RELEASE...
#
# KERNEL_RELEASE must be exact (`uname -r` form): resolve latest/previous/
# first first, with build-rpi-debs.sh / build-ubuntu-debs.sh --resolve.
#
# Environment:
#   TAG       Release tag to check. Empty: no release to compare against,
#             so every kernel is printed.
#   VERSION   Package version, PACKAGE_VERSION from the tag's dkms.conf.
#   SUFFIX    Version suffix, e.g. -ubuntu26.04 (default: none).
#   ARCH      Debian architecture, e.g. arm64.
#   FORCE     true: print every kernel, attached or not.
#   REPO, GH_TOKEN, GITHUB_API  The repository and how to reach it.
#   ON_MISSING_RELEASE  What to do if TAG has no Release: build (print
#             every kernel, the default) or fail.
#
# Exits non-zero only on a lookup error, or a missing Release with
# ON_MISSING_RELEASE=fail.

die() {
	echo "error: $*" >&2
	exit 1
}

: "${VERSION:?VERSION must be set}"
: "${ARCH:?ARCH must be set}"
SUFFIX="${SUFFIX:-}"
FORCE="${FORCE:-false}"
TAG="${TAG:-}"
GITHUB_API="${GITHUB_API:-https://api.github.com}"

[ $# -gt 0 ] || die "no kernel releases given"

all() {
	printf '%s\n' "$@"
}

if [ -z "$TAG" ]; then
	echo "No release tag: building every kernel." >&2
	all "$@"
	exit 0
fi

: "${REPO:?REPO must be set}"
: "${GH_TOKEN:?GH_TOKEN must be set}"

body="$(mktemp)"
trap 'rm -f "$body"' EXIT
code=$(curl -sSL -o "$body" -w '%{http_code}' \
	"$GITHUB_API/repos/$REPO/releases/tags/$TAG" \
	-H "Authorization: Bearer $GH_TOKEN" \
	-H "Accept: application/vnd.github+json") || die "couldn't reach the GitHub API"
case "$code" in
200) ;;
404)
	[ "${ON_MISSING_RELEASE:-build}" != fail ] ||
		die "no GitHub Release for $TAG -- run the Release workflow (push the tag) first"
	echo "No GitHub Release for $TAG: building every kernel." >&2
	all "$@"
	exit 0
	;;
*) die "GitHub API returned HTTP $code for the $TAG release" ;;
esac
# Only completed uploads: a failed one can leave an asset behind in the
# "starter" state, which the attach step replaces.
existing=$(jq -r '.assets[] | select(.state == "uploaded") | .name' "$body")

for rel in "$@"; do
	name="sinput-modules-${rel}_${VERSION}${SUFFIX}_${ARCH}.deb"
	# GitHub stores '+' in asset names as '.'.
	stored=$(printf '%s' "$name" | tr '+' '.')
	if printf '%s\n' "$existing" | grep -qxF "$stored"; then
		if [ "$FORCE" = true ]; then
			echo "On $TAG already, rebuilding (force): $stored" >&2
			echo "$rel"
		else
			echo "On $TAG already, skipping: $stored" >&2
		fi
	else
		echo "Not on $TAG yet, building: $stored" >&2
		echo "$rel"
	fi
done
