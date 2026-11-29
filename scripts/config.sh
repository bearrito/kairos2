# Shared settings for the build scripts. Sourced, not executed.
# Every external image is pinned here so a reviewer can see exactly what runs.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

AURORABOOT_IMAGE="quay.io/kairos/auroraboot:v4.7.0"
KAIROS_INIT_IMAGE="quay.io/kairos/kairos-init:v4.7.0"

IMAGE_STD="kairos-ros2"        # standard boot (GRUB) OS image
IMAGE_TB="kairos-ros2-tb"      # Trusted Boot OS image (unsigned; signed by build-uki.sh)

KEY_ORG="bearrito.github.io"   # name embedded in the Secure Boot certs (CN <org>-PK/-KEK/-db)
KEYS_DIR="$ROOT/keys"          # private + public keys; gitignored and dockerignored
BUILD_DIR="$ROOT/build"        # standard ISOs, upgrade tarballs
TB_DIR="$ROOT/build/tb"        # Trusted Boot ISOs and staged public keys

die() { echo "error: $*" >&2; exit 1; }

# Kairos requires a semver version string, e.g. v0.1.1
require_version() {
  [[ "${1:-}" =~ ^v[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]] \
    || die "version must be semver like v0.1.1 (got '${1:-}')"
}

# Run a command, printing it first so the log shows exactly what was executed.
run() { printf '+'; printf ' %q' "$@"; echo; "$@"; }
