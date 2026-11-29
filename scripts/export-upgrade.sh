#!/usr/bin/env bash
# Export a standard-boot image as a tarball for an offline upgrade.
#
#   scripts/export-upgrade.sh v0.1.1
#     input : kairos-ros2:v0.1.1 (from scripts/build-image.sh)
#     output: build/kairos-ros2-v0.1.1.tar (+ .sha256)
#
# On the node:  sudo kairos-agent upgrade --source ocifile:/path/to/kairos-ros2-v0.1.1.tar
#
# Standard boot only. Trusted Boot nodes need an image signed by build-uki
# (-t container); that path isn't scripted yet because it hasn't been tested.
set -euo pipefail
source "$(dirname "$0")/config.sh"

VERSION="${1:-}"; require_version "$VERSION"
IMAGE="$IMAGE_STD:$VERSION"
docker image inspect "$IMAGE" >/dev/null 2>&1 || die "$IMAGE not found; run scripts/build-image.sh $VERSION"

OUT="$BUILD_DIR/$IMAGE_STD-$VERSION.tar"
mkdir -p "$BUILD_DIR"
run docker save "$IMAGE" -o "$OUT"
(cd "$BUILD_DIR" && sha256sum "$(basename "$OUT")" > "$(basename "$OUT").sha256")
ls -lh "$OUT" "$OUT.sha256"
