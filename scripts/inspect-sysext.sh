#!/usr/bin/env bash
# Inspect and verify a sysext before deploying it. Read-only, no root needed:
# works on copies extracted to a temp dir, deleted on exit.
#
#   scripts/inspect-sysext.sh build/sysext/<name>-<version>.sysext.raw
#
# Checks:
#   1. GPT layout: root (erofs), root-verity, root-verity-sig partitions
#   2. the signature's certificate fingerprint == keys/db.pem
#   3. the PKCS#7 signature over the root hash verifies against keys/db.pem
#   4. the dm-verity hash tree matches the signed root hash (veritysetup verify)
#   5. the partition UUIDs are derived from that root hash (systemd convention)
# Then lists the files the sysext would merge and prints its extension-release.
#
# Needs: sfdisk (util-linux), jq, openssl, veritysetup (cryptsetup-bin), fsck.erofs (erofs-utils)
set -euo pipefail
source "$(dirname "$0")/config.sh"

RAW="${1:-}"; [[ -f "$RAW" ]] || die "usage: $0 <file.sysext.raw>"
for t in sfdisk jq openssl veritysetup fsck.erofs; do
  command -v "$t" >/dev/null || die "$t not found (apt install util-linux jq openssl cryptsetup-bin erofs-utils)"
done
[[ -f "$KEYS_DIR/db.pem" ]] || die "missing $KEYS_DIR/db.pem"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fail=0
ok()  { echo "OK    $*"; }
bad() { echo "FAIL  $*"; fail=1; }

# --- 1. partitions --------------------------------------------------------------
PT="$(sfdisk --json "$RAW")"
part() {  # part ''|-verity|-verity-sig <field>   e.g. part -verity-sig start
  # Names are root-<arch>, root-<arch>-verity, root-<arch>-verity-sig; <arch>
  # itself contains '-' (x86-64), so classify by suffix rather than by pattern.
  jq -r --arg s "$1" --arg f "$2" '
    .partitiontable.partitions[]
    | select(.name | startswith("root-"))
    | select(
        if   $s == "-verity-sig" then (.name | endswith("-verity-sig"))
        elif $s == "-verity"     then (.name | endswith("-verity"))
        else (.name | test("-verity(-sig)?$") | not) end)
    | .[$f]' <<<"$PT"
}
extract() { dd if="$RAW" of="$2" bs=512 skip="$(part "$1" start)" count="$(part "$1" size)" status=none; }

echo "== Partitions"
jq -r '.partitiontable.partitions[] | "      \(.name)  start=\(.start) size=\(.size) uuid=\(.uuid)"' <<<"$PT"
for s in '' '-verity' '-verity-sig'; do
  [[ -n "$(part "$s" start)" ]] || bad "missing root$s partition"
done
(( fail )) && { echo "RESULT: FAILED"; exit 1; }

extract ''            "$WORK/root.erofs"
extract '-verity'     "$WORK/verity"
extract '-verity-sig' "$WORK/sig"

SIG_JSON="$(tr -d '\000' < "$WORK/sig")"
ROOT_HASH="$(jq -r .rootHash <<<"$SIG_JSON")"
printf '%s' "$ROOT_HASH" > "$WORK/roothash"
jq -r .signature <<<"$SIG_JSON" | base64 -d > "$WORK/sig.p7"
echo "      root hash: $ROOT_HASH"

# --- 2. which key signed it ----------------------------------------------------------
echo; echo "== Signature (against $KEYS_DIR/db.pem)"
want_fp="$(openssl x509 -in "$KEYS_DIR/db.pem" -outform DER | sha256sum | cut -d' ' -f1)"
got_fp="$(jq -r .certificateFingerprint <<<"$SIG_JSON")"
[[ "$got_fp" == "$want_fp" ]] && ok "certificate fingerprint matches db.pem" \
  || bad "certificate fingerprint $got_fp != db.pem $want_fp"

# --- 3. signature is valid -----------------------------------------------------------
if openssl cms -verify -binary -inform DER -in "$WORK/sig.p7" -content "$WORK/roothash" \
     -certfile "$KEYS_DIR/db.pem" -CAfile "$KEYS_DIR/db.pem" -purpose any -out /dev/null 2>/dev/null; then
  ok "PKCS#7 signature over the root hash verifies"
else
  bad "PKCS#7 signature does NOT verify"
fi

# --- 4. data matches the signed hash ---------------------------------------------------
echo; echo "== dm-verity"
veritysetup verify "$WORK/root.erofs" "$WORK/verity" "$ROOT_HASH" >/dev/null 2>&1 \
  && ok "hash tree matches the signed root hash" || bad "hash tree does NOT match the root hash"

# --- 5. partition UUIDs derive from the root hash --------------------------------------
uuid_hex() { tr -d '-' <<<"$1" | tr 'A-F' 'a-f'; }
[[ "$(uuid_hex "$(part '' uuid)")$(uuid_hex "$(part '-verity' uuid)")" == "$ROOT_HASH" ]] \
  && ok "partition UUIDs derive from the root hash" || bad "partition UUIDs don't match the root hash"

# --- contents --------------------------------------------------------------------
echo; echo "== Files merged onto the node"
fsck.erofs --extract="$WORK/tree" "$WORK/root.erofs" >/dev/null 2>&1 || bad "could not read erofs filesystem"
(cd "$WORK/tree" && find . -mindepth 1 \( -type f -o -type l \) -printf '%M %8s  /%P%l\n' \
  | sed -E 's#(/[^ ]*)(\.\./.*)$#\1 -> \2#' | sort -k3)
outside="$(cd "$WORK/tree" && find . -mindepth 1 -maxdepth 1 ! -name usr -printf '/%P\n')"
[[ -z "$outside" ]] && ok "only /usr content" || echo "NOTE  content outside /usr: $outside"
[[ -d "$WORK/tree/usr/local" ]] && bad "/usr/local content: Kairos does not merge it from sysexts"

echo; echo "== extension-release"
for f in "$WORK"/tree/usr/lib/extension-release.d/*; do
  echo "      $(basename "$f")"; sed 's/^/        /' "$f"; echo
done

echo
if (( fail )); then echo "RESULT: FAILED"; exit 1; else echo "RESULT: all checks passed"; fi
