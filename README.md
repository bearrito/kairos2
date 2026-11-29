# kairos2: ROS 2 on Kairos

A ROS 2 Jazzy publisher/subscriber, packaged as an immutable [Kairos](https://kairos.io) OS
image (Ubuntu 24.04). The image can be built two ways from the same Dockerfile:

- **Standard boot**: GRUB; the OS image lives on disk as `active.img` / `passive.img`.
- **Trusted Boot**: systemd-boot + a signed Unified Kernel Image (UKI), Secure Boot with our
  own keys, and TPM-sealed disk encryption.

## Layout
| Path | What |
|---|---|
| `ros2_ws/src/kairos_demo` | ament_python package: `talker` publishes `std_msgs/String` on `/chatter` every 1 s, `listener` logs it, `launch/demo.launch.py` starts both |
| `Dockerfile` | Kairos OS image: Ubuntu 24.04 + ROS 2 Jazzy + workspace, finalized by `kairos-init` |
| `docker/ros-demo.service` | systemd unit that runs the launch file on boot (enabled by default) |
| `scripts/` | every build, signing and verification step (see [Scripts](#scripts)); versions pinned in `scripts/config.sh` |
| `keys/` | **gitignored.** Secure Boot + TPM PCR signing keys (see Trusted Boot) |
| `build/` | **gitignored.** ISOs, upgrade tarballs, VM disks, TPM state |

## Host requirements
Ubuntu 24.04 host with Docker (buildx), KVM (`/dev/kvm`, user in `kvm` group), `qemu-system-x86`,
`ovmf`, and for Trusted Boot `swtpm`, plus `xorriso mtools sbsigntools` for `verify-uki-iso.sh`.
Kairos tooling (`kairos-init`, AuroraBoot) runs as containers, pinned in `scripts/config.sh`.

## Scripts
Every artifact is produced by a script; nothing is built by hand.

| Script | Produces | From |
|---|---|---|
| `build-image.sh [--tb] vX.Y.Z` | `kairos-ros2:vX.Y.Z` or `kairos-ros2-tb:vX.Y.Z` (Docker image) | Dockerfile |
| `build-iso.sh vX.Y.Z` | `build/…-vX.Y.Z.iso` (standard installer) | `kairos-ros2:vX.Y.Z` |
| `export-upgrade.sh vX.Y.Z` | `build/kairos-ros2-vX.Y.Z.tar` (+ `.sha256`) for `ocifile:` upgrades | `kairos-ros2:vX.Y.Z` |
| `genkeys.sh` | `keys/` (refuses to overwrite existing keys) | – |
| `build-uki.sh vX.Y.Z` | `build/tb/…-vX.Y.Z-uki.iso` (signed Trusted Boot installer) | `kairos-ros2-tb:vX.Y.Z` + `keys/` |
| `verify-uki-iso.sh <iso>` | nothing (read-only checks) | a `-uki.iso` |
| `vm.sh [--tb] install\|run\|reset` | `build/vm*/` (VM disk, UEFI vars, TPM state) | an ISO |

Each script prints every docker command before running it (`+ docker …`).

## Local ROS development
```bash
cd ros2_ws
source /opt/ros/jazzy/setup.bash
colcon build --symlink-install
source install/setup.bash
ros2 launch kairos_demo demo.launch.py
```

## Kairos image notes
- On Kairos, `/opt` and `/etc/systemd` are persistent bind mounts. Anything the image ships there
  is copied once on first boot and **not** refreshed by upgrades. So ROS lives in `/usr/lib/ros`
  (with an `/opt/ros` symlink), the workspace in `/usr/lib/ros_ws`, and the unit and its enable
  symlink in `/usr/lib/systemd/system`. `systemctl status` therefore shows the unit as
  `disabled; preset: enabled`, which is expected; it still starts on boot.
- The rootfs is read-only; the service sets `ROS_HOME=/var/lib/ros`, `ROS_LOG_DIR=/var/log/ros`.
- `VERSION` must be semver; it lands in `/etc/kairos-release`. Bump it for every image you deploy.

---

## Standard boot

### Build
```bash
scripts/build-image.sh v0.1.1
```

### Install ISO
```bash
scripts/build-iso.sh v0.1.1
```
Produces `build/kairos-ubuntu-24.04-core-amd64-generic-<version>.iso`. No cloud-config is
baked in (`/config.yaml` on the ISO is empty); all configuration is entered at install time.

### Install (attended), in the test VM
```bash
scripts/vm.sh install     # newest build/*.iso, 40G disk, GTK window
```
The live ISO starts the installer web UI. Open **http://localhost:8080**, select `/dev/vda`,
paste a cloud-config, install, then power off and close QEMU.
```yaml
#cloud-config
hostname: kairos-ros-test
users:
  - name: <you>
    passwd: <password>
    groups: [admin]
    ssh_authorized_keys:
      - github:<github-username>
```
```bash
scripts/vm.sh run         # boot the installed disk
VMUSER=<you>
ssh -p 2222 "$VMUSER@localhost"
```
> Don't press Ctrl+Alt+F*n* in the QEMU window: the host desktop captures it and switches
> the **host's** VT. Plain keys (Esc, arrows, Enter) reach the VM.

### Upgrade (no registry)
Kairos upgrades take the **image**, not an ISO. `ocifile:` is a documented upgrade source
(alongside `oci:`, `dir:`, `file:`).
```bash
scripts/export-upgrade.sh v0.1.1
scp -P 2222 build/kairos-ros2-v0.1.1.tar "$VMUSER@localhost:"      # trailing ':' = remote
ssh -p 2222 "$VMUSER@localhost" "sudo kairos-agent upgrade --source ocifile:/home/$VMUSER/kairos-ros2-v0.1.1.tar"
ssh -p 2222 "$VMUSER@localhost" sudo reboot
```
The new image becomes **active**; the previous one becomes **passive**.

### Rollback
| Slot | Contains | Boot it |
|---|---|---|
| active | latest upgrade | default entry |
| passive | previous active | GRUB entry **Kairos (fallback)**, one-time |
| recovery | image from install time | GRUB entry **Kairos recovery** |

Permanent rollback = run `kairos-agent upgrade` again with the older image.
`kairos-agent reset` (from recovery) rewrites active from recovery and by default **wipes the
persistent partition**.

### Disk layout after install
| Partition | Contents |
|---|---|
| EFI | bootloader |
| OEM | cloud-config from install (users, keys, hostname), kept across upgrades |
| Recovery | install-time image |
| State | `active.img`, `passive.img` |
| Persistent | `/home`, `/var/log`, `/opt`, `/etc/systemd`, `/usr/local`, … bind-mounted over the RO root |

---

## Trusted Boot

The whole OS (kernel + initrd + cmdline + rootfs) is one signed UKI per slot, booted by
systemd-boot under Secure Boot and loaded into RAM. The OEM and persistent partitions are
LUKS-encrypted and unlocked by the TPM only if the measured boot matches a policy signed by
our PCR key. The kernel cmdline is part of the signature: changing boot options means a new
UKI. You can't upgrade between standard boot and Trusted Boot; switching means a reinstall.

### Keys (do this once, guard forever)
```bash
scripts/genkeys.sh      # org name and expiry (3650 days) are set in scripts/config.sh / the script
```
| File | Role | Secret? |
|---|---|---|
| `PK.*`, `KEK.*`, `db.*` | Secure Boot hierarchy (CN `bearrito.github.io-PK/-KEK/-db`); KEK and db lists also contain Microsoft's certs (default; removing them can brick hardware that needs MS-signed option ROMs) | `*.key` **yes**; `.pem/.der/.esl/.auth` public |
| `db.key` + `db.pem` | sign the EFI binaries (systemd-boot, UKIs) | `db.key` **yes** |
| `tpm2-pcr-private.pem` | signs the TPM PCR policy that unlocks the encrypted disk | **yes** |
| `PK.auth`, `KEK.auth`, `db.auth` | what firmware enrolls | no |

**Every upgrade must be signed with these same keys.** If they're lost, Trusted Boot machines
can only be reinstalled, never upgraded. Back up `keys/` outside this repo. It's in
`.gitignore` **and** `.dockerignore`, so it never enters git or a Docker build context.

### Build the image
```bash
scripts/build-image.sh --tb v0.1.1
```
`TRUSTED_BOOT` defaults to `false`, so the standard build is unchanged.

### Build the signed installer ISO
```bash
scripts/build-uki.sh v0.1.1
```
Only the three public `.auth` files go in the `--public-keys` directory (AuroraBoot places it on
the ISO); the two private signing keys are mounted as individual read-only files. The header of
`build-uki.sh` lists which key is used for what.
Produces `build/tb/kairos-ubuntu-24.04-core-amd64-generic-<version>-uki.iso` (~1.1 GB; the UKI
alone is ~1 GB, so give machines ≥ 8 GB RAM).

Verify before booting it (needs `xorriso mtools sbsigntools`):
```bash
scripts/verify-uki-iso.sh build/tb/kairos-ubuntu-24.04-core-amd64-generic-v0.1.1-uki.iso
```
It checks that every `.efi` verifies against `keys/db.pem`, that the only key files are
`PK.auth`/`KEK.auth`/`db.auth`, that no PEM private key is present, and prints `loader.conf`
(expect `secure-boot-enroll if-safe`).

### Key enrollment
The ISO's systemd-boot uses `secure-boot-enroll if-safe`: it auto-enrolls `loader/keys/auto/*`
**only when the firmware is in Secure Boot setup mode and it's running in a VM**.
- **Test VM:** `scripts/vm.sh --tb` starts OVMF with an empty variable store (setup mode),
  so keys enroll automatically on first boot.
- **Physical machines:** put Secure Boot in setup mode (clear the PK in firmware setup), then
  enroll from the systemd-boot menu entry, or import the `.auth`/`.der` files in the firmware's
  key-management screen. Also: TPM 2.0 / fTPM enabled, **fast boot disabled**, firmware able
  to boot large (>32 MB) EFI files.

### Install (attended), in the test VM
```bash
scripts/vm.sh --tb install    # newest build/tb/*.iso; Secure Boot OVMF, swtpm TPM 2.0, 8G RAM
```
Web UI at **http://localhost:8081**, same cloud-config as above (encryption needs no config).
```bash
scripts/vm.sh --tb run
ssh -p 2223 "$VMUSER@localhost"
```
The VM's TPM state lives in `build/vm-tb/tpm/` and holds the disk-unlock secret: delete it and
the install can't be unlocked. `scripts/vm.sh --tb reset` wipes disk, UEFI vars and TPM together.

### Verify on the running system
```bash
sudo bootctl status            # Secure Boot: enabled (user); Setup Mode: user;
                               # Stub: systemd-stub; Measured UKI: yes; TPM2 Support: yes
ls /efi/EFI/kairos/            # active.efi passive.efi recovery.efi
findmnt /                      # RAM-backed root, no active.img
cat /sys/kernel/security/lockdown

V=/sys/firmware/efi/efivars    # which keys are enrolled
strings $V/PK-8be4df61-93ca-11d2-aa0d-00e098032b8c  | grep -E 'bearrito|Microsoft'
strings $V/KEK-8be4df61-93ca-11d2-aa0d-00e098032b8c | grep -E 'bearrito|Microsoft'
strings $V/db-d719b2cb-3d3a-4596-a3bc-dad00e67656f  | grep -E 'bearrito|Microsoft'

sudo systemd-analyze pcrs      # PCR 7 = Secure Boot state, PCR 11 = UKI
sudo sha256sum /run/systemd/tpm2-pcr-public-key.pem   # compare with host:
                               # openssl pkey -in keys/tpm2-pcr-private.pem -pubout | sha256sum
lsblk -o NAME,FSTYPE,LABEL,SIZE,MOUNTPOINT            # crypto_LUKS for OEM + persistent
```

### Upgrades
Not done yet. The documented Trusted Boot flow builds a **signed** upgrade image with the same keys
(`build-uki -t container ...`) and upgrades with `kairos-agent upgrade --source oci:<registry>/<image>`.
Never upgrade a Trusted Boot node from the plain `kairos-ros2-tb` image. A local-registry test loop
is still to be designed.

---

## Deploying to a physical machine
1. Write the ISO to USB (check the device with `lsblk`; `dd` overwrites the target):
   `sudo dd if=build/<iso> of=/dev/sdX bs=4M status=progress oflag=sync`
2. Boot it, open `http://<machine-ip>:8080` from another host, install with your cloud-config.
3. Upgrade as above, replacing `-p 2222 "$VMUSER@localhost"` with the machine's address.
