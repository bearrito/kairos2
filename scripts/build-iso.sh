#!/usr/bin/env bash
# Build the standard-boot (GRUB) installer ISO from a local image.
#
#   scripts/build-iso.sh v0.1.1
#     input : kairos-ros2:v0.1.1 (from scripts/build-image.sh), read from local Docker
#     output: build/kairos-ubuntu-24.04-core-amd64-generic-v0.1.1.iso (+ .sha256)
#
# No cloud-config is baked in: all configuration is entered at install time.
set -euo pipefail
source "$(dirname "$0")/config.sh"

VERSION="${1:-}"; require_version "$VERSION"
IMAGE="$IMAGE_STD:$VERSION"
docker image inspect "$IMAGE" >/dev/null 2>&1 || die "$IMAGE not found; run scripts/build-image.sh $VERSION"

mkdir -p "$BUILD_DIR"
# The Docker socket lets AuroraBoot read the image from local Docker (no registry).
run docker run --rm \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v "$BUILD_DIR":/output \
  "$AURORABOOT_IMAGE" build-iso --output /output/ "oci:$IMAGE"

echo
ls -lh "$BUILD_DIR"/*"$VERSION"*.iso*
