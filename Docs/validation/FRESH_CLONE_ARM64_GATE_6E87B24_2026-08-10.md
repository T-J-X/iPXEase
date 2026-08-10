# Fresh-clone arm64 gate — `6e87b24` — 2026-08-10

The exact pushed commit `6e87b244ad6fb6d4158ef9566376c9f58c5a1a3a` was cloned
with `--no-hardlinks` into an isolated temporary checkout and validated with
the pinned Xcode 27 toolchain.

## Results

- SwiftPM products: 20/168/372/79 test runs, 639 tests total, all passed.
- Generated arm64 Debug app build succeeded.
- Production app fixture guard passed.
- Q2 compatibility workflow smoke passed its structural manifest/checklist
  validation.
- Retained log:
  `.build/validation/fresh-check-6e87b24-20260810.log`

This proves checkout reproducibility and the local build/test lane only. The
Q2 smoke is structural scaffolding; it is not evidence of a client seeing a
PXEase menu, an installer entrypoint, a physical boot, unattended completion,
Secure Boot acceptance, helper replacement/rollback, or signed distribution.
