#!/usr/bin/env bash
# Build a signed Kairos system extension (sysext) from sysexts/<name>/.
#
#   scripts/build-sysext.sh robot-info v0.1.0
#   scripts/build-sysext.sh patch-listener v0.1.0
#     input : sysexts/<name>/Dockerfile (+ sysext.conf), keys/db.key + keys/db.pem
#     output: build/sysext/<name>-<version>.sysext.raw (+ .sha256)
#
# Steps:
#   1. docker build sysexts/<name>  -> image kairos-sysext-<name>:<version>
#      AuroraBoot uses ONLY THE LAST LAYER, so each Dockerfile ends with
#      FROM scratch + a single COPY of the files to ship (under /usr).
#   2. auroraboot sysext -> erofs image + dm-verity + signature, written as
#      a GPT disk image (.sysext.raw), with an extension-release file
#      (ID=_any) generated for it.
#
# Always signed with the Secure Boot db key: Trusted Boot nodes only load
# sysexts signed with an enrolled key; standard-boot nodes don't enforce
# signatures yet, so the same signed file works on both.
set -euo pipefail
source "$(dirname "$0")/config.sh"

NAME="${1:-}"; VERSION="${2:-}"
[[ -n "$NAME" && -d "$ROOT/sysexts/$NAME" ]] || die "usage: $0 <name> <version>  (name = a directory in sysexts/)"
require_version "$VERSION"
SRC="$ROOT/sysexts/$NAME"
for f in db.key db.pem; do
  [[ -f "$KEYS_DIR/$f" ]] || die "missing $KEYS_DIR/$f; run scripts/genkeys.sh"
done

SERVICE_RELOAD=false
[[ -f "$SRC/sysext.conf" ]] && source "$SRC/sysext.conf"

IMAGE="kairos-sysext-$NAME:$VERSION"
EXT_NAME="$NAME-$VERSION"
OUT_DIR="$BUILD_DIR/sysext"
mkdir -p "$OUT_DIR"

run docker build -t "$IMAGE" --build-arg VERSION="$VERSION" "$SRC"

extra=()
[[ "$SERVICE_RELOAD" == true ]] && extra+=(--service-reload)

run docker run --rm \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v "$OUT_DIR":/out \
  -v "$KEYS_DIR/db.key":/signing/db.key:ro \
  -v "$KEYS_DIR/db.pem":/signing/db.pem:ro \
  "$AURORABOOT_IMAGE" sysext \
    --private-key /signing/db.key --certificate /signing/db.pem \
    --output /out "${extra[@]}" \
    "$EXT_NAME" "$IMAGE"

RAW="$OUT_DIR/$EXT_NAME.sysext.raw"
[[ -f "$RAW" ]] || die "expected $RAW was not produced (see output above)"
(cd "$OUT_DIR" && sha256sum "$(basename "$RAW")" > "$(basename "$RAW").sha256")
echo
ls -lh "$RAW" "$RAW.sha256"
echo "Next: scripts/inspect-sysext.sh $RAW"
