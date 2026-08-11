#!/bin/sh
#
# Set up the IETF editor multi-root dev container workspace in the current
# directory:
#
#   wget -O - https://raw.githubusercontent.com/rfc-editor-drafts/editor-start/refs/heads/main/setup.sh | sh
#
# The repository contents are unpacked as plain files: there is no .git
# directory and the result is not a git repository.
#
# Add -y to accept the prompts without asking:
#
#   wget -O - https://.../setup.sh | sh -s -- -y

set -eu

REPO="rfc-editor-drafts/editor-start"
BRANCH="main"
TARBALL_URL="https://codeload.github.com/$REPO/tar.gz/refs/heads/$BRANCH"

DEST=$PWD

ASSUME_YES=0
case "${1:-}" in
	-y|--yes) ASSUME_YES=1 ;;
	"") ;;
	*) echo "usage: setup.sh [-y]" >&2; exit 2 ;;
esac

# When this script is piped into sh, its own text is on stdin, so answers have
# to be read from the terminal rather than from stdin.
confirm() {
	printf '%s [y/N] ' "$1"
	if [ "$ASSUME_YES" -eq 1 ]; then
		echo "y"
		return 0
	fi
	# -r /dev/tty is not enough: the device node exists even when the process
	# has no controlling terminal. Opening it in a subshell is the real test.
	if ! (: < /dev/tty) 2>/dev/null; then
		echo
		echo "error: no terminal available to read a reply; re-run with -y to accept." >&2
		exit 1
	fi
	IFS= read -r reply < /dev/tty || reply=""
	case "$reply" in
		[Yy] | [Yy][Ee][Ss]) return 0 ;;
		*) return 1 ;;
	esac
}

for cmd in tar sed; do
	if ! command -v "$cmd" >/dev/null 2>&1; then
		echo "error: '$cmd' is required but not on PATH." >&2
		exit 1
	fi
done

download() {
	if command -v curl >/dev/null 2>&1; then
		curl -fsSL "$1" -o "$2"
	elif command -v wget >/dev/null 2>&1; then
		wget -q -O "$2" "$1"
	else
		echo "error: neither curl nor wget is available." >&2
		exit 1
	fi
}

# ---------------------------------------------------------------------------
# 1. Confirm the target directory
# ---------------------------------------------------------------------------

echo "This will set up the editor workspace in:"
echo
echo "    $DEST"
echo

if [ -n "$(ls -A "$DEST" 2>/dev/null)" ]; then
	echo "Note: this directory is not empty. An empty directory is recommended,"
	echo "but not required; existing files are left alone unless the repository"
	echo "contains a file of the same name."
	echo
fi

if ! confirm "Set up the workspace here?"; then
	echo
	echo "Nothing was changed. cd to the directory you want to use and run this again."
	exit 1
fi

# ---------------------------------------------------------------------------
# 2. Fetch the repository as a tarball (no .git, so it is not a git repo)
# ---------------------------------------------------------------------------

TMP=$(mktemp -d "${TMPDIR:-/tmp}/editor-start.XXXXXX")
trap 'rm -rf "$TMP"' EXIT INT HUP TERM

echo
echo "Downloading $REPO ($BRANCH)..."
download "$TARBALL_URL" "$TMP/repo.tar.gz"

# Top-level names the tarball will unpack, so any collisions can be shown
# before anything is written.
tar -tzf "$TMP/repo.tar.gz" \
	| sed -e 's|^[^/]*/||' -e 's|/.*$||' \
	| sed -e '/^$/d' \
	| sort -u > "$TMP/names"

CLOBBER=""
while IFS= read -r name; do
	if [ -e "$DEST/$name" ]; then
		CLOBBER="$CLOBBER  $name
"
	fi
done < "$TMP/names"

if [ -n "$CLOBBER" ]; then
	echo
	echo "These entries already exist here and will be overwritten:"
	printf '%s' "$CLOBBER"
	echo
	if ! confirm "Overwrite them?"; then
		echo
		echo "Nothing was changed."
		exit 1
	fi
fi

# ---------------------------------------------------------------------------
# 3. Unpack
# ---------------------------------------------------------------------------

tar -xzf "$TMP/repo.tar.gz" --strip-components=1 -C "$DEST"
chmod +x "$DEST"/*.sh 2>/dev/null || true

echo
echo "🎉 Workspace ready in $DEST"
echo
echo "Next steps:"
echo "  ./add-repo.sh            add a draft repository to the workspace"
echo "  ./start.sh               open the workspace in the dev container"
echo "  ./refresh-devcontainer.sh    rebuild the dev container from the latest image"
