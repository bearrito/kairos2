#!/usr/bin/env bash
# Local KVM test VM for the Kairos install/upgrade loop.
#
#   scripts/vm.sh [--tb] install [iso]   boot from ISO (attended install), disk attached
#   scripts/vm.sh [--tb] run             boot the installed disk
#   scripts/vm.sh [--tb] reset           delete the VM disk, UEFI vars (and TPM state)
#
#   --tb  Trusted Boot VM: Secure Boot OVMF starting in setup mode (keys
#         auto-enroll), swtpm TPM 2.0, 8G RAM. Separate disk in build/vm-tb,
#         ISO from build/tb/. Without it: standard GRUB VM in build/vm.
#
# SSH into the guest: ssh -p 2222 "$VMUSER@localhost"   (--tb: port 2223)
# Installer web UI (live ISO only): http://localhost:8080 (--tb: 8081)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TB=false
if [[ "${1:-}" == "--tb" ]]; then TB=true; shift; fi

if $TB; then
  VMDIR="$ROOT/build/vm-tb"
  ISODIR="$ROOT/build/tb"
  OVMF_CODE=/usr/share/OVMF/OVMF_CODE_4M.secboot.fd
  # Empty variable store = no PK enrolled = Secure Boot setup mode, so the
  # installer's systemd-boot auto-enrolls our keys. (The .ms.fd variant has
  # Microsoft keys pre-enrolled and would block that.)
  OVMF_VARS_TEMPLATE=/usr/share/OVMF/OVMF_VARS_4M.fd
  MEM="${MEM:-8192}"
  SSH_PORT="${SSH_PORT:-2223}"
  WEBUI_PORT="${WEBUI_PORT:-8081}"
else
  VMDIR="$ROOT/build/vm"
  ISODIR="$ROOT/build"
  OVMF_CODE=/usr/share/OVMF/OVMF_CODE_4M.fd
  OVMF_VARS_TEMPLATE=/usr/share/OVMF/OVMF_VARS_4M.fd
  MEM="${MEM:-4096}"
  SSH_PORT="${SSH_PORT:-2222}"
  WEBUI_PORT="${WEBUI_PORT:-8080}"
fi
DISK="$VMDIR/disk.qcow2"
VARS="$VMDIR/OVMF_VARS.fd"
TPMDIR="$VMDIR/tpm"
DISK_SIZE="${DISK_SIZE:-40G}"
CPUS="${CPUS:-4}"

case "${1:-}" in
  install|run) ;;
  reset) rm -rf "$DISK" "$VARS" "$TPMDIR"; echo "VM reset: $VMDIR"; exit 0 ;;
  *) sed -n '2,13p' "$0"; exit 1 ;;
esac

mkdir -p "$VMDIR"
[[ -f "$DISK" ]] || qemu-img create -f qcow2 "$DISK" "$DISK_SIZE" >/dev/null
[[ -f "$VARS" ]] || cp "$OVMF_VARS_TEMPLATE" "$VARS"

common=(
  -enable-kvm -cpu host -smp "$CPUS" -m "$MEM"
  -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE"
  -drive if=pflash,format=raw,file="$VARS"
  -drive if=virtio,format=qcow2,file="$DISK"
  -netdev user,id=n0,hostfwd=tcp:127.0.0.1:"$SSH_PORT"-:22,hostfwd=tcp:127.0.0.1:"$WEBUI_PORT"-:8080
  -device virtio-net-pci,netdev=n0
  -display gtk
)

if $TB; then
  # Secure Boot OVMF needs SMM so the guest OS can't tamper with the
  # variable store.
  common+=(-machine q35,smm=on -global driver=cfi.pflash01,property=secure,value=on)
  # TPM 2.0 emulator. State persists in $TPMDIR and holds the disk-unlock
  # secrets: losing it means reinstalling. --terminate: exits with QEMU.
  mkdir -p "$TPMDIR"
  SOCK="$TPMDIR/swtpm.sock"
  rm -f "$SOCK"
  swtpm socket --tpm2 --tpmstate dir="$TPMDIR" \
    --ctrl type=unixio,path="$SOCK" --terminate \
    --log file="$TPMDIR/swtpm.log",level=20 --daemon
  for _ in $(seq 50); do [[ -S "$SOCK" ]] && break; sleep 0.1; done
  common+=(-chardev socket,id=chrtpm,path="$SOCK"
           -tpmdev emulator,id=tpm0,chardev=chrtpm -device tpm-tis,tpmdev=tpm0)
else
  common+=(-machine q35)
fi

case "$1" in
  install)
    ISO="${2:-$(ls -t "$ISODIR"/*.iso | head -1)}"
    echo "Booting installer: $ISO"
    exec qemu-system-x86_64 "${common[@]}" -cdrom "$ISO" -boot order=d,menu=on
    ;;
  run)
    exec qemu-system-x86_64 "${common[@]}" -boot order=c
    ;;
esac
