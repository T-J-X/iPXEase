# Fresh-clone arm64 gate — 2026-08-10

The final synchronized checkout was cloned locally with `--no-hardlinks` from
the exact pushed repository tip:

```text
a21a8cb48b1c5d9b7cd4cb0318f93d5664c90c68
```

Command run in the fresh clone:

```sh
DEVELOPER_DIR=/Applications/Xcode-27-beta-3.app/Contents/Developer \
  ARCHS=arm64 ./Scripts/check.sh
```

Retained log: `.build/validation/fresh-check-a21a8cb-20260810.log`
(local, ignored).

Result: exit 0. The serial SwiftPM products passed 20 + 168 + 369 + 79 =
636 tests. The same checkout completed the generated arm64 Debug build,
production-content fixture guard, and Q2 compatibility workflow structural
smoke.

This verifies checkout reproducibility and local build integrity only. The Q2
result checks required workflow/scaffold files; it does not contain client
packet captures, console/entrypoint proof, cleanup proof, or physical PXE
acceptance. Q0/Q1/Q2 client evidence, unattended installation, Secure Boot,
the physical ASUS gate, helper replacement/rollback, and signed distribution
remain open.

This exact-tip run supersedes the earlier `39275db` fresh-clone evidence
retained below in the validation history.
