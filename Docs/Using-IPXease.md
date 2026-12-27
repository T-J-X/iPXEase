# Using IPXease

This guide covers the recovered October source and subsequent review changes.
Use the [workboard](validation/SOFTWARE_COMPLETION_WORKBOARD_2026-10-10.md) for the exact
built and installed candidate; the guide itself is not a test result. The local
test-client, Windows preparation/archive, derived-candidate test, worker-export
and recipe-trust workflows below are integrated in the October 10 source.
Combined validation and Build 125 installation/interaction checks remain pending,
as do native Windows and physical results. An older installed app may not contain
these controls.

## Add an installer

Drop an ISO into **Image Library**, or choose it with the import control.
IPXease checks the contents and prepares supported boot files. The original ISO
is read-only source material. A filename or AI suggestion cannot make an
unsupported image ready for network boot.

For an older managed Windows image, open its details:

- **Recheck & Prepare Windows ISO** prepares an image that still needs action.
- **Refresh Windows Setup Information** updates an already prepared image that
  lacks the Setup version needed for driver delivery. It keeps the ISO, prepared
  boot files and saved profile links.

Current deterministic Windows preparation accepts supported x64 Windows 10/11
layouts with a single `install.wim`. Split WIMs, `install.esd`, other architectures
and arbitrary custom layouts do not acquire support from recognition alone.

### Download and retain an ISO

In **Downloads**, choose **Download Only** to keep a verified ISO for later
or **Download & Import** to add it to Image Library after verification.
For **Add Custom Source…**, verify the publisher, exact byte count, SHA-256
and permitted HTTPS hosts independently before trusting the source.

**Resume** checks the saved file size. It can append bytes only when the
source confirms a matching file version. A download may restart from
the beginning after a pause or interruption. Reaching 100%
means the bytes have arrived. Wait for **SHA-256 verified** and the final
job status before using the ISO.

**Remove History** also removes any job-owned partial file. For a retained
Download Only file, **Delete ISO & Remove History** permanently deletes the
ISO. Use **Show in Finder** and save a separate copy first if needed.
A separately imported library image stays in place. If the job changed while
you were reviewing it, refresh the catalog and check the current file before
confirming again.

## Configure a profile

Open **Boot Profiles** and create or edit the profile for the selected image.
**Setup Assistant** can guide the choices and open a disabled draft for review.
Its optional Apple on-device advice and local ISO recognition are separate
features. Neither saves, enables or starts a profile automatically.

For attended Windows installation over the network, choose **Manual** and
**Provider-managed authenticated SMB** under Windows source access. IPXease
creates temporary access credentials for the connecting PC. **Local source**
requires the ISO to be attached directly to that PC or VM.

Save the reviewed profile, then enable it. If a requirement is missing, the
editor explains it. You can disable a profile or remove an invalid option to
repair it. Earlier review notes remain available without overriding the
image's current readiness.

## Add drivers when needed

In the profile's **Windows drivers** section, choose **Choose Driver Package
Folder…** and select an extracted x64 package. For Intel VMD, select the folder
containing `iaStorVD.inf` and its companion files. Save the profile to attach
the prepared package.

Driver delivery requires Windows 11, an inspected Windows Setup/WinPE version
from Windows 11 24H2 or later, and the protected network source. The version of
`install.wim` alone does not establish that capability. If an older library
entry needs refreshed Setup information, refresh it in Image Library and reopen
the profile.

The **Drivers** page distinguishes an inventory record from a package attached
to a profile and shows linked profiles. **Remove from Inventory** preserves the
original folder and prepared files; detach profile references first. This route
delivers files for Windows to load. It does not establish signature acceptance,
device compatibility or offline DISM servicing.

## Prepare a Windows candidate with reviewed drivers

The **Drivers → Open Windows Preparation…** workflow uses an approved Windows
worker configured separately with Windows/ADK tools and SSH access. Use **Export
Windows Worker…** to copy the worker source and setup guides into a new folder,
then **Show Exported Worker Folder** to find it. Follow the guide on Windows and
review the configuration example before provisioning; exporting does not install
or run the worker, create keys, or approve tools or host keys. Choose its
existing SSH alias, reviewed host-key file, public signing key and approved tool
policy; then use **Review Worker Setup…** and **Enroll Reviewed Worker**. IPXease
does not install that worker or accept an unknown SSH host key automatically.

Select a prepared Windows profile with its extracted driver package and import
current target inventory. The inventory is information you reviewed, not proof
that IPXease inspected the PC. **Prepare Plan for Review** shows the exact image,
profile, drivers and target facts. Review them before **Review and Start
Preparation…**. Preparation keeps the original ISO and saved profile unchanged.

A verified worker result is retained as a separate, unqualified boot WIM. The new
**Test Prepared Copy…** action reviews that exact candidate for an attended PC
test, using the normal network preflight and Stop controls. The route is
implemented in source; its combined and runtime checks remain pending. Preparation alone never adds the candidate to the
ordinary boot menu or proves installation, hardware compatibility or Secure Boot.
If cancellation or interruption leaves cleanup uncertain, use **Check Worker Cleanup** before retrying; closing the screen does not prove the worker stopped.

For a driver archive, use **Drivers → Extract Driver Archive…** and **Worker
Setup…** if enrollment is needed. Select ZIP or CAB, **Choose Driver Archive…**,
then **Prepare Extraction Plan**. Review its limits and source identity before
**Review and Start Extraction…** and **Start Reviewed Extraction**. Only ordinary
ZIP and single-cabinet CAB are accepted; encrypted/multipart archives, ZIP64 and
executable installers are unsupported. Original files remain unchanged.

Review the retained file and package inventory. **Add to Drivers Inventory…**
adds a source record without attaching it to a profile. To attach one resolved
flat package, select its INF and **Prepare Selected Package**, choose the Windows
profile, then **Open Profile for Package Review…**. In that profile's editor use
**Review Prepared Driver Package** to apply it to the unsaved draft. Review,
Save and Enable remain separate; stale profile/image/draft changes require a new
review. Unsupported closures show a reason instead of being silently attached.
Proprietary vendor EXE installers still require trusted external extraction.
Combined and native Windows checks remain pending; extraction does not prove
signature acceptance, device compatibility or successful installation.

## Try an optional local test client

Use **Overview → Local test client → Set Up Provider…** to select your separately
installed, reviewed QEMU and BIOS/UEFI firmware. Source currently accepts QEMU
11.1.2. For UEFI, choose a matching CODE/VARS pair. **Inspect Selected Files** shows
the provider identity; **Register Reviewed Provider** confirms those exact files.
This setup does not start a VM or PXE, and QEMU is not required for physical PCs.

After resolving server and network prerequisites, **Configure Test Boot…** opens
the explicit client launch controls. A temporary install disk, if selected, is
removed after the client stops. Stop/Quit wait for owned client and bridge cleanup.
Local Test Boot is separate from Qualification Capture; a VM result does not prove
physical boot or Secure Boot support. Live-provider checks remain pending for the
combined candidate.

## Review and trust a local recipe

Open **Settings → Recipe Packs → Open Recipe Editor**. Validate the current draft
and inspect its generated script. Explicitly list or create a local signing
identity, select it, then **Prepare Signing Review**. Review the frozen manifest
and public-key fingerprint before **Sign Reviewed Recipe**.

Signing does not grant trust. Stop the server, then separately confirm **Trust
This Exact Pack**, **Install Inactive** and **Activate**. A signed export uses
`.pxerecipepack`; a JSON draft or unsigned review cannot be installed as a signed
pack. **Review Local Trust** exposes revocation and **Review for Trust Again** for
the original stored archive. Reapproval does not sign, activate or start PXE.
Custom recipes remain experimental, and an activated recipe cannot make unsupported
media Ready. Live signing, trust and installed UI checks remain pending.

## Start a network installation

Select the Mac's wired interface and resolve preflight issues. The router keeps
issuing IP addresses; IPXease supplies proxyDHCP boot information.

For the explicit attended Windows trial route, use **Try on a PC**, review the
network details and choose **Start Network Installation**. Wait for a current
**Online** status in **Overview**. Verify that the intended profile is in
the **Published** menu before selecting IPv4 network boot on the wired PC.
Windows Setup keeps target-disk selection interactive.

If status is stale or disconnected, check **Overview** and **Diagnostics**.
Use **Refresh Status** when offered. A previous Online observation cannot
confirm the current server or menu. To change profiles, choose **Stop Server**
and wait for shutdown confirmation. If cleanup is uncertain, keep the Mac
and the current installation intact while you review the reported issue.
Opening IPXease alone never starts the server.

Normal menu eligibility and a trial are separate from a saved profile's Enabled
state. Unsupported or incomplete images stay out of the menu. Successful local
preparation does not prove the result on a physical PC or Secure Boot support.
Physical testing is deferred during the current software completion pass.

## Settings and activity

**Settings → General → Guided App Setup** revisits initial setup. It can finish
while offline; network requirements are checked when starting the server.
Settings also contains the six app icons and optional AI choices.

**Operations → Refresh** reloads catalog operations and download status. Closing
Operations does not cancel work. Cancellation of AI may briefly show that it is
finishing; another inference request waits for the previous worker to exit.

Protected Windows source setup now has bounded readiness retries; it never
falls back to guest access or weaker verification. If diagnostics report unknown
worker ownership, restart the Mac and reopen IPXease to complete cleanup.
Restarting only the helper is insufficient. Automatic presentation of that
startup detail in the app remains an open follow-on; do not assume every generic
helper-unavailable message has this cause.

### Check for an update

Use **Settings → Updates** to review the installed version and build. If
the build has a configured feed, stop the server and let active work finish
before choosing **Check for Updates…**. IPXease confirms that the service
is idle. If it cannot confirm current status, refresh the service connection
and retry. If the Mac sleeps during a check, start a new check after waking.
If Settings shows **Retry Safe Installation**, let active work finish and
choose it to confirm that services have stopped. Keep the existing app,
helper and catalog together during recovery.

If an update pauses because session observations were interrupted, keep
PXE stopped. Quit and reopen IPXease, then check for updates again. A warning
that a retained client session has no recorded end needs separate review.
Keep the server stopped and send a private support summary. Leave the catalog
and session history intact.

### Prepare a support request

1. In **Settings → Advanced**, choose **Copy Support Summary**. Paste it into
   a private draft. It contains the app version and build, server status,
   preflight state and counts. It leaves out log text, addresses and paths.
   Stale, unavailable, running or missing checks have no current result counts.
2. Add the step you tried, the result you expected, what happened instead and
   whether the problem repeats. Note the macOS version and whether you were
   working offline or with a client. Include only what the recipient needs.
3. If more detail is needed, **Copy Diagnostics and Activity** in Settings
   uses the latest available snapshot, even when Activity is paused.
   **Activity → Copy Report** includes the entire live or paused snapshot,
   even when search or filters hide every row. On a visible row, **Copy Full
   Report** uses the same snapshot. **Copy Event** copies only that row.
   **Diagnostics → Copy Report** includes recovery steps. Review all copied
   text for device names, addresses, file paths and identifiers before sharing
   it through an approved private channel.
   Never include passwords, tokens, private keys, installation media or catalogs.

These actions use the system clipboard. IPXease does not send a support
request. If a copy fails, retry and check what you pasted before sending it.

Core local deployment does not require a cloud account. Live sign-in and licence/
entitlement services remain external dependencies. The workboard records the
remaining combined build, installed, Windows-worker and deferred physical checks;
source implementation does not mark those checks complete.
