#!/usr/bin/env bash
# Verify a Trusted Boot ISO before booting it. Read-only: produces no artifact
# except a temporary extraction directory, which is deleted on exit.
#
#   scripts/verify-uki-iso.sh build/tb/<name>-uki.iso
#
# Checks:
#   1. every .efi on the ISO verifies against keys/db.pem
#   2. the only key material is the three public .auth files for enrollment
#   3. no private key (PEM "PRIVATE KEY" block) appears anywhere in the EFI image
#   4. prints loader.conf (expect: secure-boot-enroll if-safe)
#
# Needs: xorriso, mtools (mcopy), sbsigntools (sbverify), openssl
set -euo pipefail
source "$(dirname "$0")/config.sh"

ISO="${1:-}"; [[ -f "$ISO" ]] || die "usage: $0 <uki-iso>"
for t in xorriso mcopy sbverify; do
  command -v "$t" >/dev/null || die "$t not found (apt install xorriso mtools sbsigntools)"
done
[[ -f "$KEYS_DIR/db.pem" ]] || die "missing $KEYS_DIR/db.pem"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

xorriso -osirrox on -indev "$ISO" -extract /efiboot.img "$WORK/efiboot.img" >/dev/null 2>&1 \
  || die "no /efiboot.img in $ISO (is this a build-uki ISO?)"
mkdir "$WORK/esp"
mcopy -s -n -i "$WORK/efiboot.img" ::/* "$WORK/esp/"

fail=0
echo "== Files in the ISO's EFI image"
(cd "$WORK/esp" && find . -type f -printf '%10s  %P\n' | sort -k2)

echo; echo "== Signatures (against $KEYS_DIR/db.pem)"
while IFS= read -r -d '' efi; do
  if sbverify --cert "$KEYS_DIR/db.pem" "$efi" >/dev/null 2>&1; then
    echo "OK    ${efi#$WORK/esp/}"
  else
    echo "FAIL  ${efi#$WORK/esp/}"; fail=1
  fi
done < <(find "$WORK/esp" -type f -iname '*.efi' -print0)

echo; echo "== Enrollment keys"
expected="KEK.auth PK.auth db.auth"
found="$(cd "$WORK/esp/loader/keys/auto" 2>/dev/null && ls | sort | tr '\n' ' ' | sed 's/ $//')"
if [[ "$found" == "$expected" ]]; then echo "OK    loader/keys/auto: $found"
else echo "FAIL  loader/keys/auto: '$found' (expected '$expected')"; fail=1; fi

echo; echo "== Private key scan"
if grep -rlaE 'BEGIN ([A-Z]+ )?PRIVATE KEY' "$WORK/esp" >/dev/null; then
  echo "FAIL  private key material found:"; grep -rlaE 'BEGIN ([A-Z]+ )?PRIVATE KEY' "$WORK/esp"; fail=1
else
  echo "OK    no PEM private keys"
fi

echo; echo "== loader/loader.conf"
cat "$WORK/esp/loader/loader.conf"

echo
if (( fail )); then echo "RESULT: FAILED"; exit 1; else echo "RESULT: all checks passed"; fi
