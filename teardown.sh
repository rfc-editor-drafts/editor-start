#!/bin/sh
#
# Stop and delete the dev container for this folder, along with the images that
# were built for it. Nothing in this directory is touched: your drafts, the
# workspace file and the dev container definition all stay where they are.
#
# Requires: docker. Run this on the host, not inside the dev container.
#
# Usage: ./teardown.sh [-y] [--keep-images] [--all]
#
#   -y, --yes       do not ask for confirmation
#   --keep-images   remove the container but keep the built images
#   --all           also remove the base image named in devcontainer.json

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
DEVCONTAINER_JSON="$SCRIPT_DIR/.devcontainer/devcontainer.json"

ASSUME_YES=0
KEEP_IMAGES=0
REMOVE_BASE=0

for arg in "$@"; do
	case "$arg" in
		-y | --yes) ASSUME_YES=1 ;;
		--keep-images) KEEP_IMAGES=1 ;;
		--all) REMOVE_BASE=1 ;;
		*)
			echo "usage: $(basename "$0") [-y] [--keep-images] [--all]" >&2
			exit 2
			;;
	esac
done

if [ -n "${REMOTE_CONTAINERS:-}" ] || [ -f /.dockerenv ]; then
	echo "error: run this on the host, not inside the dev container." >&2
	exit 1
fi

if ! command -v docker >/dev/null 2>&1; then
	echo "error: 'docker' is not installed or not on PATH." >&2
	exit 1
fi

# ---------------------------------------------------------------------------
# 1. Find what belongs to this folder
# ---------------------------------------------------------------------------
#
# Both VS Code and the devcontainer CLI label containers with the host path
# they were created from, so this only ever matches this project.

CONTAINERS=$(docker ps -a \
	--filter "label=devcontainer.local_folder=$SCRIPT_DIR" \
	--format '{{.ID}}')

# Images built for the container: the one it runs, plus the intermediate
# "-features" image the "-features-uid" image is derived from.
IMAGES=""
for c in $CONTAINERS; do
	img=$(docker inspect --format '{{.Config.Image}}' "$c" 2>/dev/null || true)
	case "$img" in
		vsc-*)
			IMAGES="$IMAGES $img"
			case "$img" in
				*-uid) IMAGES="$IMAGES ${img%-uid}" ;;
			esac
			;;
	esac
done

# If the container is already gone, fall back to matching the build images by
# name. They are called vsc-<folder>-<sha256 of the folder path>-features[-uid],
# so the hash picks out this folder exactly even though the container that
# would have named them is no longer around.
if [ -z "$CONTAINERS" ] && [ "$KEEP_IMAGES" -eq 0 ]; then
	if command -v sha256sum >/dev/null 2>&1; then
		HASH=$(printf '%s' "$SCRIPT_DIR" | sha256sum | cut -d ' ' -f 1)
	elif command -v shasum >/dev/null 2>&1; then
		HASH=$(printf '%s' "$SCRIPT_DIR" | shasum -a 256 | cut -d ' ' -f 1)
	else
		HASH=""
	fi

	if [ -n "$HASH" ]; then
		PATTERN="vsc-*-$HASH-*"
	else
		PATTERN="vsc-$(basename "$SCRIPT_DIR")-*"
	fi

	IMAGES=$(docker images --filter "reference=$PATTERN" --format '{{.Repository}}' || true)
fi

# Drop duplicates and images that no longer exist.
FOUND_IMAGES=""
for img in $IMAGES; do
	case " $FOUND_IMAGES " in
		*" $img "*) continue ;;
	esac
	if docker image inspect "$img" >/dev/null 2>&1; then
		FOUND_IMAGES="$FOUND_IMAGES $img"
	fi
done
IMAGES=$FOUND_IMAGES
[ "$KEEP_IMAGES" -eq 0 ] || IMAGES=""

BASE_IMAGE=""
if [ "$REMOVE_BASE" -eq 1 ] && [ -f "$DEVCONTAINER_JSON" ]; then
	BASE_IMAGE=$(sed -n 's/.*"image"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$DEVCONTAINER_JSON" | head -n 1)
	if [ -n "$BASE_IMAGE" ] && ! docker image inspect "$BASE_IMAGE" >/dev/null 2>&1; then
		BASE_IMAGE=""
	fi
fi

if [ -z "$CONTAINERS" ] && [ -z "$IMAGES" ] && [ -z "$BASE_IMAGE" ]; then
	echo "No dev container or images found for $SCRIPT_DIR; nothing to do."
	exit 0
fi

# ---------------------------------------------------------------------------
# 2. Show it and confirm
# ---------------------------------------------------------------------------

echo "Tearing down the dev container for:"
echo
echo "    $SCRIPT_DIR"
echo

if [ -n "$CONTAINERS" ]; then
	echo "Containers to remove:"
	for c in $CONTAINERS; do
		echo "  $(docker ps -a --filter "id=$c" --format '{{.ID}}  {{.Names}}  ({{.State}})')"
	done
	echo
fi

if [ -n "$IMAGES" ]; then
	echo "Images to remove:"
	for img in $IMAGES; do
		echo "  $img  $(docker images --filter "reference=$img" --format '{{.Size}}' | head -n 1)"
	done
	echo
fi

if [ -n "$BASE_IMAGE" ]; then
	echo "Base image to remove (it will be pulled again next time):"
	echo "  $BASE_IMAGE  $(docker images --filter "reference=$BASE_IMAGE" --format '{{.Size}}' | head -n 1)"
	echo
fi

echo "Your drafts, workspace.code-workspace and .devcontainer are not affected."
echo "Any VS Code window attached to this container will be disconnected."
echo

if [ "$ASSUME_YES" -eq 0 ]; then
	printf 'Remove them? [y/N] '
	IFS= read -r reply || reply=""
	case "$reply" in
		[Yy] | [Yy][Ee][Ss]) ;;
		*)
			echo "Nothing was removed."
			exit 1
			;;
	esac
fi

# ---------------------------------------------------------------------------
# 3. Remove
# ---------------------------------------------------------------------------

for c in $CONTAINERS; do
	echo "Removing container $c ..."
	docker rm --force --volumes "$c" >/dev/null
done

for img in $IMAGES $BASE_IMAGE; do
	echo "Removing image $img ..."
	docker rmi "$img" >/dev/null || echo "warning: could not remove image $img" >&2
done

echo
echo "🧹 Dev container removed."
echo "Run ./start.sh to build and open it again."
