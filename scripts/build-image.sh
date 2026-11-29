#!/usr/bin/env bash
# Build the Kairos OS container image from the Dockerfile.
#
#   scripts/build-image.sh v0.1.1          -> kairos-ros2:v0.1.1     (standard boot, GRUB)
#   scripts/build-image.sh --tb v0.1.1     -> kairos-ros2-tb:v0.1.1  (Trusted Boot, unsigned)
#
# No keys are involved here: keys/ is excluded by .dockerignore, and the
# Trusted Boot image is signed later by scripts/build-uki.sh.
set -euo pipefail
source "$(dirname "$0")/config.sh"

TB=false
if [[ "${1:-}" == "--tb" ]]; then TB=true; shift; fi
VERSION="${1:-}"; require_version "$VERSION"

if $TB; then IMAGE="$IMAGE_TB"; else IMAGE="$IMAGE_STD"; fi

run docker build \
  -t "$IMAGE:$VERSION" \
  --build-arg VERSION="$VERSION" \
  --build-arg TRUSTED_BOOT="$TB" \
  --build-arg KAIROS_INIT="$KAIROS_INIT_IMAGE" \
  "$ROOT"

echo
echo "Built $IMAGE:$VERSION"
run docker run --rm --entrypoint grep "$IMAGE:$VERSION" -E 'KAIROS_RELEASE=|KAIROS_TRUSTED_BOOT=' /etc/kairos-release
