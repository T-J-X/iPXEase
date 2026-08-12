# Phase 0 physical IPv4 feasibility test plan

**Status:** procedure only; not executed
**Target host adapter:** `en7`
**Target client:** representative supported x86_64 IPv4 client
**Network:** wired, same layer 2 as one existing router/DHCP authority
**Media:** one official supported Ubuntu LTS Desktop x86-64 image
**Terminal success:** installer/live entrypoint only; no installation or client-disk mutation

## 1. Purpose and claim boundary

This is the first bounded feasibility gate. It answers one question:

> Can this Mac, on `en7`, coexist with the existing router's IPv4 DHCP service and take one representative supported x86_64 client through ProxyDHCP, TFTP, iPXE, the HTTP menu, and one verified Ubuntu LTS installer/live entrypoint?

A successful run proves only that exact topology, media version, firmware mode, adapter, and build. It does not prove:

- Windows, wimboot, WinPE, SMB, or installation;
- Secure Boot;
- IPv6 or DHCPv6;
- Wi-Fi PXE or UEFI HTTP Boot;
- legacy BIOS unless that is the explicitly recorded firmware path;
- multi-user authorization or destructive library behavior;
- general or arbitrary ISO compatibility;
- signed/notarized public release readiness;
- stress, concurrency, hostile-LAN resistance, or soak behavior.

## 2. Mandatory safety boundary

Proceed only when every item is true:

- The Mac and representative client are connected by wire to the same controlled layer-2 LAN/VLAN as exactly one existing router DHCP authority.
- `en7` is the Mac's selected active Ethernet interface and its numeric IPv4/netmask are recorded immediately before the run.
- Wi-Fi is not selected by PXE Studio. Do not treat simultaneous `en0` activity as part of the test.
- Router configuration is not changed. PXE Studio remains proxy-only.
- The client data is backed up. No disk installation, partitioning, formatting, recovery write, or unattended answer file is allowed.
- The client uses its supported UEFI or legacy BIOS IPv4 network-boot path with Secure Boot disabled for this gate, unless the test record explicitly chooses a different capability-supported path.
- No competing DHCP/PXE/TFTP service is present.
- The official ISO, publisher checksums, signature evidence, exact byte count, and final SHA-256 are retained.
- The extracted kernel and initrd are manually confirmed non-empty and plausible before Start.
- Packet capture is running before PXE Studio services start.
- One operator is responsible for Start, client selection, Stop, Quit, and evidence notes.

Stop immediately if:

- more than one normal DHCP lease authority is observed;
- PXE Studio appears to allocate a client IPv4 lease or provide normal router/DNS lease settings;
- any listener binds an unintended interface/address;
- the selected interface/address changes;
- the generated script points to a hostname, Wi-Fi address, external path, or unexpected port;
- required boot assets are empty, missing, symlinks, implausibly small, or not beneath the managed image asset directory;
- iPXE loops back to TFTP repeatedly;
- the client reaches a destructive disk screen or begins installation;
- Stop/Quit cannot be confirmed.

## 3. Required topology and evidence folder

Record a topology sketch in the run notes:

```text
existing router/DHCP authority
  └── controlled wired switch/VLAN
      ├── Mac: en7, <MAC_IPV4>/<PREFIX>
      └── representative client: wired NIC, DHCP client, capability-supported IPv4 network boot
```

Create a dedicated evidence directory outside the repository, for example:

```zsh
phase0_evidence_root="/Users/terry/Documents/PXE-Phase0-Evidence/$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p "$phase0_evidence_root"
```

The final directory should contain:

- `RUN_NOTES.md` with operator, date/time zone, topology, build/commit, interface, router, client, firmware, ISO, and every decision;
- `MEDIA_PROVENANCE.txt`, publisher checksum files, signature verification output, local SHA-256, and byte count;
- `INTERFACE_BEFORE.txt` and `INTERFACE_AFTER.txt`;
- `LISTENERS_BEFORE.txt`, `LISTENERS_RUNNING.txt`, and `LISTENERS_AFTER.txt`;
- bounded `phase0-en7-*.pcap` capture files;
- exact generated `dnsmasq.conf`, `menu.ipxe`, and selected image script copied as text evidence;
- `ASSET_PREFLIGHT.txt` with exact kernel/initrd paths, types, sizes, and hashes;
- packet-number annotations for router lease, ProxyDHCP, TFTP, option 175, menu, image script, and assets;
- photographs/screenshots of iPXE and the Ubuntu entrypoint;
- `CLEANUP.txt` covering processes, listeners, shares, mounts, ledgers, Stop, and Quit;
- `RESULT.md` containing PASS/FAIL/INCONCLUSIVE and the narrow claim earned.

Do not copy operating-system ISO bytes or secrets into the Git repository.

## 4. Select and verify the one image

### 4.1 Image choice

Use one official Ubuntu 24.04.x LTS Desktop `amd64` ISO from Canonical's official release infrastructure. The exact point release must still be available from an official source and is recorded in the run. This family matches the baseline built-in `24.04*` Ubuntu LTS recipe and provides the expected `casper/vmlinuz` and `casper/initrd*` layout.

Do not use:

- a derivative, respin, torrent file without separately verified final content, community remaster, or pre-release;
- Ubuntu Server and Desktop in the same run;
- a renamed file whose provenance cannot be reconstructed;
- media whose publisher checksum/signature cannot be independently verified.

### 4.2 Publisher verification

Download the ISO, `SHA256SUMS`, and its publisher signature from official Canonical infrastructure. Verify the checksum document's signature with the Ubuntu CD Image signing key whose full fingerprint was independently checked from Canonical documentation and a second trusted Canonical channel. Retain the key fingerprint and verification output.

Then calculate the local ISO hash and byte count:

```zsh
ubuntu_iso="/absolute/path/to/ubuntu-24.04.x-desktop-amd64.iso"
shasum -a 256 "$ubuntu_iso" | tee "$phase0_evidence_root/ISO_SHA256.txt"
stat -f 'bytes=%z file=%N' "$ubuntu_iso" | tee "$phase0_evidence_root/ISO_SIZE.txt"
```

The calculated hash must exactly equal the signed publisher `SHA256SUMS` entry. Copy the signature verification output, checksum documents, source URLs, retrieval time, and full signing-key fingerprint into `MEDIA_PROVENANCE.txt`. A hash copied from an unverified mirror page is insufficient.

If GPG/signature verification cannot be completed, stop. Do not substitute “download completed” or HTTPS alone for independently verified publisher integrity.

## 5. Host and network preflight

### 5.1 Record the exact baseline

Record, without changing network state:

```zsh
date -u
sw_vers
git -C /Users/terry/Documents/PXE rev-parse HEAD
ifconfig en7
networksetup -getinfo "USB 10/100/1G/2.5G LAN"
route -n get default
/usr/sbin/ipconfig getpacket en7
```

If the network-service display name differs, record the discovered exact name rather than guessing. Confirm that `en7` is up/running Ethernet with one intended numeric IPv4 and a contiguous netmask. Record the router DHCP `server_identifier` from cached lease evidence, but do not treat the Mac's cached lease as proof of the client lease; the PCAP provides that proof.

### 5.2 Confirm no conflicts before Start

Record:

```zsh
sudo lsof -nP -iUDP:67 -iUDP:69 -iUDP:4011 -iTCP:8080
pgrep -alf 'PXEStudioDaemon|PXEHTTPServer|dnsmasq'
/usr/sbin/sharing -l -f json
hdiutil info
```

Expected precondition:

- no PXE Studio dnsmasq or HTTP data-plane child;
- no unintended UDP 67/69/4011 or TCP 8080 listener;
- no `PXEStudio-…` SMB share;
- no PXE Studio ISO inspection mount.

The launch daemon control process may be present and idle after approval. That is acceptable only if there are no data-plane listeners.

### 5.3 Run application diagnostics

In PXE Studio production mode:

1. Select `en7` explicitly.
2. Confirm the displayed numeric IPv4 equals the independently recorded `en7` address.
3. Confirm ProxyDHCP-only mode and TCP 8080.
4. Enable/approve the helper if required and record its status/build/signature context.
5. Run diagnostics.
6. Require a successful wired-interface check, cached router-DHCP identifier, required component/version check, and no port conflict.
7. Record firewall status. Do not disable the firewall as a shortcut; record and approve only the expected signed component if macOS prompts.

Do not press Start yet.

## 6. Import and manually inspect managed boot assets

Import the one verified ISO and wait until all import work finishes. Do not Quit or start another import during Phase 0.

Record:

- catalogue image UUID;
- managed ISO path, exact byte count, and SHA-256;
- matched recipe identifier and release;
- readiness/status message;
- exact generated menu/image script paths;
- exact extracted kernel and initrd paths.

Before Start, inspect the two required extracted assets using the resolved image UUID:

```zsh
image_id="<EXACT-CATALOG-UUID>"
asset_root="/Library/Application Support/PXE Studio/Library/Assets/$image_id"
sudo find "$asset_root" -maxdepth 3 -type f -print -exec stat -f 'bytes=%z mode=%Sp file=%N' {} \;
sudo file "$asset_root/casper/vmlinuz" "$asset_root/casper/initrd"
sudo shasum -a 256 "$asset_root/casper/vmlinuz" "$asset_root/casper/initrd"
```

If the selected point release uses a different declared initrd filename, substitute only the exact path recorded by the classifier and generated script.

Manual acceptance requires:

- both paths are regular files beneath the exact managed `Assets/<UUID>` root;
- neither is a symlink;
- both have size greater than zero and sizes plausible for an Ubuntu kernel/initrd, with the exact sizes recorded;
- `file` output is plausible for a Linux kernel and compressed/initramfs payload;
- generated script paths and hashes refer to these exact managed files;
- the generated Ubuntu script uses only the recorded numeric `en7` IPv4 and TCP 8080;
- the managed `source.iso` route resolves to the imported ISO with the publisher-verified SHA-256.

This manual check is a mandatory mitigation for `cand-iso-readiness`; a Ready badge alone is not approval.

## 7. Start bounded packet capture before services

Use a bounded full-UDP plus TCP-8080 capture on `en7`. Capturing all UDP is intentional because TFTP data moves from port 69 to negotiated transfer ports.

In a dedicated terminal:

```zsh
sudo tcpdump -i en7 -n -s 0 -U -C 100 -W 4 \
  -w "$phase0_evidence_root/phase0-en7.pcap" \
  'udp or tcp port 8080'
```

Leave it running. Confirm the first capture file exists and grows before pressing Start. Record capture start time in `RUN_NOTES.md`.

The 100 MB × 4-file ring bounds capture size. Use the controlled network because the capture can contain LAN metadata. Restrict the evidence folder after the run.

## 8. Start PXE Studio and verify listeners before booting the client

1. Press Start once in the app.
2. Record the app snapshot/time and exact configuration.
3. Immediately capture listener/process state:

```zsh
sudo lsof -nP -iUDP:67 -iUDP:69 -iUDP:4011 -iTCP:8080
pgrep -alf 'PXEStudioDaemon|PXEHTTPServer|dnsmasq'
```

4. Preserve the generated dnsmasq configuration and generated iPXE scripts as text evidence.
5. Confirm:

   - dnsmasq is using the generated proxy configuration;
   - DNS is disabled (`port=0`);
   - there is a proxy range but no address pool or `dhcp-authoritative`;
   - the selected interface is `en7`;
   - bootstrap/menu URLs use only the numeric `en7` IPv4;
   - HTTP is bound to that numeric IPv4 on TCP 8080;
   - no SMB share exists;
   - the app remains responsive and heartbeats continue.

If any condition fails, press Stop, complete cleanup, mark FAIL, and do not boot the client.

## 9. Boot the representative client and collect the evidence chain

Use the client’s one-time boot menu to choose the wired IPv4 network device. Do not enable Wi-Fi PXE, IPv6 network boot, Secure Boot, or local-disk fallback for this evidence attempt.

Record approximate wall-clock time and a screen photograph at each stage.

### 9.1 Prove the router supplies the normal IPv4 lease

In the PCAP identify the client MAC and the normal DHCP DORA exchange. Record packet numbers and decoded fields showing:

- client DHCPDISCOVER/REQUEST;
- router DHCPOFFER/ACK;
- nonzero assigned client `yiaddr`/IPv4;
- router DHCP server identifier/MAC/IP;
- lease time and ordinary router/DNS/subnet options supplied by the router.

No PXE Studio packet may be credited as the normal address lease.

### 9.2 Prove PXE Studio supplies only PXE metadata

Identify the correlated PXE/ProxyDHCP response from the Mac/dnsmasq. Record packet numbers and decoded fields showing:

- PXE client architecture/option 93;
- PXE/vendor-class information;
- boot server/filename or PXE service metadata;
- no competing normal IPv4 lease, gateway, or DNS assignment by PXE Studio;
- server identity/address corresponding to `en7`.

The exact packet form may vary by firmware/dnsmasq, so judge the semantic separation: router owns the normal address lease; PXE Studio contributes the boot metadata only.

### 9.3 Prove TFTP bootstrap

Record:

- requested bootstrap filename and architecture mapping;
- RRQ to UDP 69;
- negotiated TFTP transfer flow, DATA/ACK completion, and transferred byte count;
- equality with the staged bootstrap size/hash;
- client transition to an iPXE banner or shell/menu stage.

### 9.4 Prove iPXE loop prevention

Record the second DHCP request from iPXE and option 175. Prove the reply supplies `http://<EN7_NUMERIC_IP>:8080/boot/menu.ipxe` rather than another TFTP bootstrap. There must not be a repeating DHCP/TFTP chainload cycle.

### 9.5 Prove HTTP menu and selection

Record:

- TCP connection from the client to the numeric Mac `en7` address on 8080;
- `GET /boot/menu.ipxe` and HTTP 200;
- generated menu displayed on the client;
- operator selection of the one verified Ubuntu image;
- `GET /boot/image/<UUID>.ipxe` and HTTP 200;
- the selected script's exact kernel/initrd/source URLs.

### 9.6 Prove required asset requests

Record the client requests for:

- the selected kernel;
- the selected initrd;
- the retained Ubuntu source ISO or other recipe-declared source requests.

For each, retain request path, status, content length/range behavior, and observed completion/failure. Compare exact paths, sizes, and hashes with `ASSET_PREFLIGHT.txt` where protocol evidence permits.

### 9.7 End at the installer/live entrypoint

Success for the client portion is a stable Ubuntu installer welcome screen or live-environment entrypoint showing that the verified kernel/initrd/source path started. Photograph it and record time.

Do not:

- choose an installation target;
- accept partitioning or formatting;
- mount/write the internal client disk for testing;
- create users or complete installation;
- run recovery write operations.

Power down or leave the entrypoint safely after evidence is recorded.

## 10. Stop, Quit, and prove cleanup

Keep packet capture running during cleanup.

1. In PXE Studio press Stop once and wait for authoritative Offline state.
2. Record the Stop response/time.
3. Record process/listener/share/mount state:

```zsh
sudo lsof -nP -iUDP:67 -iUDP:69 -iUDP:4011 -iTCP:8080
pgrep -alf 'PXEHTTPServer|dnsmasq'
/usr/sbin/sharing -l -f json
hdiutil info
sudo ls -la "/Library/Application Support/PXE Studio/State"
```

4. Require no PXE Studio dnsmasq/HTTP child, no UDP 67/69/4011 or TCP 8080 PXE Studio listener, no `PXEStudio-…` share, no PXE Studio ISO inspection mount, and no live owned-process ledger.
5. Quit PXE Studio normally. If the helper control process remains installed/idle, confirm again that it has no data-plane listener.
6. Relaunch the app once, confirm it reports Offline and does not auto-start data-plane services, then Quit.
7. Stop tcpdump with Control-C and record its exit/time. Do not kill unrelated processes.

If cleanup cannot be proved, keep the Mac on the controlled test network, capture the exact failure, and do not repeat Start until the issue is understood.

## 11. Packet review and result decision

Review the PCAP after the run in Wireshark or `tcpdump -r`; do not rely solely on live scrolling. Annotate packet numbers for:

1. client DHCP discover/request;
2. router offer/ack and assigned address;
3. PXE Studio ProxyDHCP/PXE metadata;
4. architecture-specific TFTP RRQ and transfer;
5. iPXE request with option 175;
6. HTTP menu GET/200;
7. image-script GET/200;
8. kernel GET/200;
9. initrd GET/200;
10. source/assets requests;
11. final client activity before Stop;
12. absence of continued service traffic after Stop.

### PASS

Mark PASS only if every required link is evidenced, Ubuntu reaches the entrypoint without client-disk mutation, and cleanup passes.

The earned claim is:

> On the recorded date, build, `en7` address, router, representative client capability/firmware configuration, and verified Ubuntu 24.04.x LTS Desktop amd64 image, PXE Studio completed one wired same-L2 IPv4 ProxyDHCP → TFTP → iPXE → HTTP menu → Ubuntu entrypoint run while the router remained the normal DHCP lease authority, and Stop/Quit removed the observed data-plane resources.

### FAIL

Mark FAIL when a required link demonstrably fails or a safety/cleanup condition is violated. Record the earliest failing step and do not generalize beyond it.

### INCONCLUSIVE

Mark INCONCLUSIVE when capture, screen, timing, hash, or cleanup evidence is insufficient even if the client appeared to progress. Repeat only after the evidence defect is corrected; do not convert appearance into a PASS.

## 12. Explicit exclusions from the first gate

Do not add any of the following to this run:

- Windows or SMB;
- Secure Boot;
- IPv6/DHCPv6;
- Wi-Fi PXE;
- installation or client-disk mutation;
- multiple images or clients;
- deletion/removal behavior;
- two-account authorization testing;
- production XPC floods, stress, resource exhaustion, hostile media/LAN, or security reproduction;
- signing/notarization/update acceptance;
- router reconfiguration or full DHCP mode.
