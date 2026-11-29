#!/usr/bin/env bash
# Sign and package the Trusted Boot image as an installer ISO.
#
#   scripts/build-uki.sh v0.1.1
#     input : kairos-ros2-tb:v0.1.1 (from scripts/build-image.sh --tb), keys/ (from scripts/genkeys.sh)
#     output: build/tb/kairos-ubuntu-24.04-core-amd64-generic-v0.1.1-uki.iso
#
# Which key does what:
#   db.key + db.pem       sign systemd-boot and the UKI (only the signature lands in the ISO)
#   tpm2-pcr-private.pem  signs the PCR 11 policy that lets the TPM unlock the disk
#                         (only the public half lands in the UKI)
#   PK/KEK/db.auth        public; copied to the ISO for firmware enrollment
#   PK.key, KEK.key       NOT used here
#
# Key handling: AuroraBoot copies the --public-keys directory onto the ISO, so it
# gets a staging dir holding only the three public .auth files. The two private
# keys it needs are mounted as individual read-only files, outside that dir.
set -euo pipefail
source "$(dirname "$0")/config.sh"

VERSION="${1:-}"; require_version "$VERSION"
IMAGE="$IMAGE_TB:$VERSION"
docker image inspect "$IMAGE" >/dev/null 2>&1 || die "$IMAGE not found; run scripts/build-image.sh --tb $VERSION"
for f in db.key db.pem tpm2-pcr-private.pem PK.auth KEK.auth db.auth; do
  [[ -f "$KEYS_DIR/$f" ]] || die "missing $KEYS_DIR/$f; run scripts/genkeys.sh"
done

PUBLIC_DIR="$TB_DIR/public-keys"
mkdir -p "$PUBLIC_DIR"
rm -f "$PUBLIC_DIR"/*
cp "$KEYS_DIR"/{PK,KEK,db}.auth "$PUBLIC_DIR"/

run docker run --rm \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v "$TB_DIR":/result \
  -v "$PUBLIC_DIR":/public-keys:ro \
  -v "$KEYS_DIR/db.key":/signing/db.key:ro \
  -v "$KEYS_DIR/db.pem":/signing/db.pem:ro \
  -v "$KEYS_DIR/tpm2-pcr-private.pem":/signing/tpm2-pcr-private.pem:ro \
  "$AURORABOOT_IMAGE" build-uki -t iso -d /result/ \
    --public-keys /public-keys \
    --tpm-pcr-private-key /signing/tpm2-pcr-private.pem \
    --sb-key /signing/db.key --sb-cert /signing/db.pem \
    "docker:$IMAGE"

ISO="$(ls -t "$TB_DIR"/*"$VERSION"*-uki.iso | head -1)"
echo
ls -lh "$ISO"
echo "Next: scripts/verify-uki-iso.sh $ISO"
