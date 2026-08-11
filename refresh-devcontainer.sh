#!/bin/sh
#
# Pull the latest base image, rebuild the dev container from scratch, and
# reopen the workspace in it. Equivalent to "Dev Containers: Rebuild Container
# Without Cache" in VS Code, but driven entirely from the terminal.
#
# Requires: docker, devcontainer (the Dev Containers CLI), code.
# Run this on the host, not from inside the dev container.
#
# Usage: ./refresh-devcontainer.sh [--no-open]

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
DEVCONTAINER_JSON="$SCRIPT_DIR/.devcontainer/devcontainer.json"

OPEN=1
case "${1:-}" in
	--no-open) OPEN=0 ;;
	"") ;;
	*) echo "usage: $(basename "$0") [--no-open]" >&2; exit 2 ;;
esac

if [ -n "${REMOTE_CONTAINERS:-}" ] || [ -f /.dockerenv ]; then
	echo "error: run this on the host, not inside the dev container." >&2
	exit 1
fi

for cmd in docker devcontainer; do
	if ! command -v "$cmd" >/dev/null 2>&1; then
		echo "error: '$cmd' is not installed or not on PATH." >&2
		exit 1
	fi
done

if [ ! -f "$DEVCONTAINER_JSON" ]; then
	echo "error: $DEVCONTAINER_JSON not found." >&2
	exit 1
fi

# ---------------------------------------------------------------------------
# 1. Pull the latest base image
# ---------------------------------------------------------------------------
#
# This step is not optional. For an image-based devcontainer.json like this
# one, a no-cache rebuild passes --no-cache to the feature layer build but not
# --pull, so it would happily reuse a stale local copy of the base image.

IMAGE=$(sed -n 's/.*"image"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$DEVCONTAINER_JSON" | head -n 1)

if [ -z "$IMAGE" ]; then
	echo "error: no \"image\" found in $DEVCONTAINER_JSON." >&2
	exit 1
fi

echo "Pulling $IMAGE ..."
docker pull "$IMAGE"

# ---------------------------------------------------------------------------
# 2. Rebuild the dev container without cache
# ---------------------------------------------------------------------------
#
# --build-no-cache only applies when the container does not already exist,
# so --remove-existing-container is what makes it take effect. Any VS Code
# window currently attached to this container will lose its connection.

echo
echo "Rebuilding the dev container without cache..."
devcontainer up \
	--workspace-folder "$SCRIPT_DIR" \
	--remove-existing-container \
	--build-no-cache

echo
echo "🎉 Dev container rebuilt."

# ---------------------------------------------------------------------------
# 3. Reopen the workspace in the freshly built container
# ---------------------------------------------------------------------------

if [ "$OPEN" -eq 0 ]; then
	exit 0
fi

if ! command -v code >/dev/null 2>&1; then
	echo "note: 'code' is not on PATH; skipping reopen." >&2
	exit 0
fi

cd "$SCRIPT_DIR"
exec sh ./start.sh
