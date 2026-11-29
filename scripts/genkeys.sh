#!/usr/bin/env bash
# Generate the Secure Boot (PK, KEK, db) and TPM PCR-policy signing keys.
#
#   scripts/genkeys.sh
#     output: keys/  (private *.key and tpm2-pcr-private.pem are mode 0600)
#
# Run ONCE per fleet. Every Trusted Boot image and upgrade must be signed with
# the same keys for the life of the machines; regenerating them means machines
# that enrolled the old keys can only be reinstalled. So this script refuses to
# run if keys/ already contains keys. Back keys/ up outside the repo.
#
# Microsoft certs are kept in KEK/db (AuroraBoot default): removing them can
# brick hardware whose option ROMs are Microsoft-signed.
set -euo pipefail
source "$(dirname "$0")/config.sh"

EXPIRATION_DAYS="${EXPIRATION_DAYS:-3650}"

if compgen -G "$KEYS_DIR/*.key" >/dev/null || [[ -e "$KEYS_DIR/tpm2-pcr-private.pem" ]]; then
  die "$KEYS_DIR already holds keys; refusing to overwrite them"
fi

mkdir -p "$KEYS_DIR"
chmod 700 "$KEYS_DIR"

# Run as the invoking user so the key files aren't owned by root.
run docker run --rm -u "$(id -u):$(id -g)" \
  -v "$KEYS_DIR":/work/keys \
  "$AURORABOOT_IMAGE" genkey --expiration-in-days "$EXPIRATION_DAYS" -o /work/keys "$KEY_ORG"

echo
ls -l "$KEYS_DIR"
for k in PK KEK db; do
  openssl x509 -in "$KEYS_DIR/$k.pem" -noout -subject -enddate
done
