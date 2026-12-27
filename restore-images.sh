#!/bin/sh
# Makes the images of stacks available while the Forgejo registry is down: pulls
# them from their GHCR mirrors and tags them with the names the stacks use.
# Images already on the host are kept.
#
# Usage:
#   ./restore-images.sh STACK_DIR...   # e.g. ~/stacks/git
#
# Needs docker or podman. Images outside the containers and greboid
# organisations have no mirror and are only listed.
set -eu

registry=git.mouse-lake.ts.net

case ${1:-} in
-h | --help | '')
	sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
	exit 0
	;;
esac

# Prints the images of compose services and jobs, and of runner labels.
images() {
	for dir; do
		[ -d "$dir" ] || { echo "$dir is not a directory" >&2; return 1; }
		find "$dir" -maxdepth 1 -type f \( -name '*.yml' -o -name '*.yaml' \) -exec \
			sed -nE "s#^ *(image: *|- *['\"]?[^ ]*:docker://)['\"]?($registry/[^ '\"]+).*#\2#p" {} +
	done | sed -E 's#(/[^/:@]+)$#\1:latest#' | sort -u
}

mirror() {
	case $1 in
	"$registry"/containers/*) echo "ghcr.io/greboid/dockerfiles/${1#"$registry"/containers/}" ;;
	"$registry"/greboid/*) echo "ghcr.io/greboid/${1#"$registry"/greboid/}" ;;
	esac
}

list=$(images "$@")
[ -n "$list" ] || { echo "no images of $registry in $*" >&2; exit 1; }

# docker first: hosts that run the stacks may have podman as well.
engine=$(command -v docker || command -v podman) || { echo "docker or podman is required" >&2; exit 1; }

failed=0
for image in $list; do
	from=$(mirror "$image")
	if [ -z "$from" ]; then
		echo "not mirrored: $image"
	elif "$engine" image inspect "$image" >/dev/null 2>&1; then
		echo "kept: $image"
	elif "$engine" pull -q "$from" >/dev/null && "$engine" tag "$from" "$image"; then
		echo "restored: $image"
	else
		echo "failed: $image from $from"
		failed=1
	fi
done
exit $failed
