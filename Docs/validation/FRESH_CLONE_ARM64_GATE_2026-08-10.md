# Fresh-clone arm64 gate — 2026-08-10

The synchronized checkout was cloned locally with `--no-hardlinks` from the
current repository tip:

```text
39275db17fc9a612faa8dbaacc4cbd487b25668c
```

Command run in the fresh clone:

```sh
DEVELOPER_DIR=/Applications/Xcode-27-beta-3.app/Contents/Developer \
  ARCHS=arm64 ./Scripts/check.sh
```

Retained log: `.build/validation/fresh-check-39275db-39275db-20260810.log`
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
