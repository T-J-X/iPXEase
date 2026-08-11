# Q0 VM readiness probe — 2026-08-10

The read-only user-net probe was run from synchronized checkout
`b822002c9792803d2efc483532a6d71b4d71462f` with QEMU 11.0.3 and the exact
Ubuntu 24.04.4 desktop ISO.

- Evidence root: `/Users/terry/Documents/PXE-Evidence/2026-08-10/q0-vm-readiness-current-aacb4ed`
- Retained wrapper log: `.build/validation/q0-vm-readiness-current-aacb4ed-20260810.log`
- ISO bytes: `6,655,619,072`
- ISO SHA-256: `3a4c9877b483ab46d7c3fbe165a0db275e1ae3cfe56a5657e5a47c2f99a99d1e`
- Interface observed: active `en7`, `192.168.68.107/24`
- vmnet bridge probe: intentionally skipped; no privilege or physical-network
  result is claimed.

The SeaBIOS user-net probes reached iPXE firmware; the ISO smoke reached the
Ubuntu GRUB menu. The OVMF user-net probes entered the UEFI shell; the ISO
smoke reported that the configured virtual DVD was not found. Every probe was
cleanly interrupted at its bounded timeout. No PXEase listener, iPXE menu,
guest installer/live marker, reboot, or client Q0/Q1 verdict was observed.

This advances emulator readiness only. It is not PXE data-plane qualification,
Ubuntu unattended-install evidence, Secure Boot evidence, or physical ASUS
acceptance. The retained result remains transport/firmware smoke, with the
bridged capture and real PXEase service path still open.

## 2026-08-11 authorized bridge readiness observation

One named Human Gate was approved for a bounded root-owned QEMU vmnet probe and
BPF capture on `en7`. The disposable SeaBIOS/iPXE client used MAC
`52:54:00:12:34:58`, reached iPXE, and received `192.168.68.119` from the
existing router DHCP authority. Retained evidence:

- QEMU/pcap bundle:
  `/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/B5-Q0-vmnet-root-fixture-20260811/`
- packet-bearing pcap SHA-256:
  `63e2904f6c014d5b1c64cd1ed1c18f0d199ed3bc9f22140d057a800c2450683a`
- decoded result: ten DHCP request/reply packets; no PXEase-owned service
  listener, ProxyDHCP reply, TFTP transfer, HTTP menu, or client terminal
  outcome.

The exact QEMU, tcpdump, and wrapper processes were stopped after the probe;
the installed PXEase daemon was not targeted. This closes neither Q0-A nor
Q0-B: the observation proves only that the authorized bridge can carry a
disposable firmware client's router-DHCP traffic. A real PXEase run with one
DHCP authority, ProxyDHCP/TFTP/HTTP generation, PCAP, and cleanup is still
required.

## 2026-08-11 installed-pair ProxyDHCP observation

The installed local pair was driven through its real UI and helper. Read-only
preflight reported 10 of 10 checks passed; the server was then started and
stopped through the UI with the explicit Stop Server confirmation. At start,
the installed library truthfully reported 7 images and 0 Ready images, so no
image was published or mutated.

Evidence:

- bounded root fixture directory:
  `/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/B5-Q0-vmnet-live-root-20260811/`
- pcap: `q0-vmnet-live.pcap`, 7,844 bytes, root-owned, with verbose decode in
  `decoded-packets-vvv.txt`
- QEMU MAC: `52:54:00:12:34:59`; router lease: `192.168.68.103`
- PXEase ProxyDHCP offer from `192.168.68.107` carried
  `http://192.168.68.107:8080/boot/menu.ipxe` and server identifier
  `192.168.68.107` on UDP 4011
- the client reached iPXE and ended `Nothing to boot` because the active
  publication had no Ready image; HTTP `/boot/menu.ipxe` consequently returned
  404, and no TFTP/HTTP boot asset transfer occurred
- post-stop checks: only installed daemon PID 832 remained; workers, port 8080,
  QEMU, and capture processes were absent

This is a `PASS` for the installed local helper/service start-stop,
ProxyDHCP-only packet path, router lease preservation, and bounded cleanup. It
is not a Q0-A/Q0-B PASS: the required published boot menu, TFTP first stage,
HTTP script/assets, and terminal client outcome remain unproved until a Ready
image is qualified.
## 2026-08-11 installed-pair empty-menu follow-up

After the approved helper/management-owner authorization was reflected in the
installed UI, a second bounded start → HTTP read → Stop run was performed
through `/Applications/PXE Studio.app`. The authoritative UI showed `Online`
on `192.168.68.107 · en7`, seven images, and zero `Ready` images.

Retained evidence:

- `/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/B5-Q0-installed-empty-menu-20260811/`
- online workers were the installed root daemon plus the installed `_pxestudio`
  HTTP and dnsmasq workers; no candidate worker was used
- `GET /boot/menu.ipxe` returned `HTTP/1.1 200 OK`, `content-length: 1061`,
  and `cache-control: no-store`, with SHA-256
  `742cd6101b080a82b2cf4464a3bc2c0a56ecb8a35dd63efdcab8958c6f8407c9`
- the menu explicitly contained “No BIOS-compatible boot profiles are
  enabled” and “No UEFI x86-64-compatible boot profiles are enabled”, then
  offered local-disk fallback only; no image/TFTP/installer route was present
- after the explicit Stop Server confirmation, only the installed root daemon
  remained and TCP 8080 refused connections

This is a `PASS` for the installed empty-publication fail-closed response and
repeatable lifecycle cleanup. It still does not close Q0-A/Q0-B: a qualified
Ready image, TFTP first stage, exact HTTP assets, and terminal client outcome
remain required.

## 2026-08-11 post-package emulator readiness rerun

A fresh bounded readiness run was executed from the current tip with QEMU
11.0.3 and the exact Ubuntu 24.04.4 desktop ISO. It intentionally skipped the
bridged/vmnet probe and performed only user-network SeaBIOS/OVMF firmware and
ISO handoff checks:

- Evidence root:
  `/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/q0-vm-readiness-post-package-20260811/`
- SeaBIOS user-net reached iPXE; the ISO handoff reached the Ubuntu GRUB menu
  with “Try or Install Ubuntu”.
- OVMF user-net ran to its bounded timeout; the OVMF ISO probe reported the
  configured virtual DVD was not found.
- Each QEMU process was interrupted at its declared timeout with exit 0 and
  no PXEase listener or client outcome was asserted.

This is a `PASS` for the bounded emulator-readiness subprobe only. It does not
close Q0-A/Q0-B/Q1, because no PXEase publication, packet-bearing client
qualification, installer terminal outcome, or unattended installation was
performed.
