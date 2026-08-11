#!/bin/sh
#
# Clone a draft repository from the rfc-editor-drafts org and add it to
# workspace.code-workspace.
#
# Requires: gh (authenticated). Works on Linux and macOS.

set -eu

ORG="rfc-editor-drafts"

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
WORKSPACE="$SCRIPT_DIR/workspace.code-workspace"

if ! command -v gh >/dev/null 2>&1; then
	echo "error: the GitHub CLI (gh) is not installed or not on PATH." >&2
	exit 1
fi

# ---------------------------------------------------------------------------
# 1. Ask for the repository name
# ---------------------------------------------------------------------------

if [ $# -gt 0 ]; then
	REPO_NAME=$1
else
	printf 'GitHub repository name (in %s): ' "$ORG"
	IFS= read -r REPO_NAME || exit 1
fi

# Trim surrounding whitespace, and accept a pasted URL or "org/repo" too.
REPO_NAME=$(printf '%s' "$REPO_NAME" | tr -d '\r' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//; s|\.git$||; s|.*/||')

if [ -z "$REPO_NAME" ]; then
	echo "error: no repository name given." >&2
	exit 1
fi

# ---------------------------------------------------------------------------
# 2. Clone it
# ---------------------------------------------------------------------------

if [ -e "$SCRIPT_DIR/$REPO_NAME" ]; then
	echo "note: $REPO_NAME already exists locally; skipping clone."
else
	echo "Cloning $ORG/$REPO_NAME ..."
	gh repo clone "$ORG/$REPO_NAME" "$SCRIPT_DIR/$REPO_NAME"
fi

# ---------------------------------------------------------------------------
# 3. Add it to the "folders" list in the workspace file
# ---------------------------------------------------------------------------

if [ ! -f "$WORKSPACE" ]; then
	echo "error: $WORKSPACE not found." >&2
	exit 1
fi

if grep -q "\"path\"[[:space:]]*:[[:space:]]*\"$REPO_NAME\"" "$WORKSPACE"; then
	echo "note: $REPO_NAME is already in $(basename "$WORKSPACE"); nothing to do."
	exit 0
fi

TMP=$(mktemp "${TMPDIR:-/tmp}/workspace.XXXXXX")
trap 'rm -f "$TMP"' EXIT INT HUP TERM

awk -v repo="$REPO_NAME" '
function count(s, ch,   i, n) {
	n = 0
	for (i = 1; i <= length(s); i++)
		if (substr(s, i, 1) == ch) n++
	return n
}
function indent_of(s,   m) {
	m = s
	sub(/[^ \t].*$/, "", m)
	return m
}

# state 0: before the "folders" key
# state 1: key seen, waiting for the opening bracket (may be the same line)
# state 2: inside the array
# state 3: entry written, copy the rest through
BEGIN { state = 0; depth = 0; n = 0; unit = "\t" }

state == 3 { print; next }

# Looking for the "folders" key.
state == 0 {
	if ($0 !~ /"folders"[ \t]*:/) {
		print
		next
	}
	base = indent_of($0)
	if (base ~ /^ +$/) unit = base               # file indents with spaces
	state = 1
	# falls through to the state 1 rule for this same line
}

# Waiting for the opening bracket.
state == 1 {
	open = index($0, "[")
	if (open == 0) {                             # bracket is on a later line
		print
		next
	}

	depth = count($0, "[") - count($0, "]")
	if (depth > 0) {                             # array continues below
		print
		state = 2
		next
	}

	# The whole array is on this line. Find its closing bracket.
	for (i = length($0); i >= 1; i--)
		if (substr($0, i, 1) == "]") { close_at = i; break }
	inner = substr($0, open + 1, close_at - open - 1)

	if (inner ~ /^[ \t]*$/) {
		# Empty: expand to the usual multi-line form.
		print substr($0, 1, open)
		print base unit "{"
		print base unit unit "\"path\": \"" repo "\""
		print base unit "}"
		print base substr($0, close_at)
	} else {
		# Already has entries: keep it on one line.
		sep = (inner ~ /,[ \t]*$/) ? "" : ", "
		print substr($0, 1, close_at - 1) sep "{ \"path\": \"" repo "\" }" substr($0, close_at)
	}
	state = 3
	next
}

# Inside the array: buffer lines until we reach the closing bracket.
state == 2 {
	depth += count($0, "[") - count($0, "]")
	if (depth > 0) {
		buf[++n] = $0
		next
	}

	# This line closes the array. Work out the indentation to use.
	entry_indent = base unit
	path_indent = base unit unit
	for (i = 1; i <= n; i++) {
		if (buf[i] ~ /^[ \t]*\{/) { entry_indent = indent_of(buf[i]) }
		if (buf[i] ~ /"path"[ \t]*:/) { path_indent = indent_of(buf[i]); break }
	}

	# Comma after the last existing entry, if there is one.
	last = 0
	for (i = 1; i <= n; i++)
		if (buf[i] ~ /[^ \t]/) last = i
	if (last > 0 && buf[last] !~ /,[ \t]*$/) buf[last] = buf[last] ","

	for (i = 1; i <= n; i++) print buf[i]
	print entry_indent "{"
	print path_indent "\"path\": \"" repo "\""
	print entry_indent "}"
	print
	state = 3
	next
}

END {
	if (state != 3) {
		print "error: could not find the folders array" > "/dev/stderr"
		exit 3
	}
}
' "$WORKSPACE" > "$TMP"

cat "$TMP" > "$WORKSPACE"

echo "🎉 Added \"$REPO_NAME\" to $(basename "$WORKSPACE")."
