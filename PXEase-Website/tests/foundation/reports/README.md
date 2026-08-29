# Quality evidence contracts

W21–W28 consume the schemas in `schemas/`. Evidence must identify the exact
commit and environment it measured. A check that could not run is `pending` or
`blocked`; it is never omitted or rewritten as a pass.

Generated reports live outside the repository by default at
`$IPXEASE_TEST_REPORT_DIR` (fallback: `/tmp/ipxease-quality`). CI uploads that tree
with the retention declared by each workflow.

Rules:

- sort object keys and stable collections before serialising;
- derive optional timestamps from `SOURCE_DATE_EPOCH` when reproducibility is
  required;
- never include credentials, raw webhook bodies, full licence material,
  customer data, private URLs, or request headers;
- screenshots use synthetic accounts and masked keys only;
- automated axe/Lighthouse results remain signals, not claims of WCAG or field
  Core Web Vitals conformance;
- manual evidence names hardware, OS, browser, assistive technology, commit,
  preview, and observed result.

The route-bundle schema is the handoff seam for W01's build report. W01 or W00
must provide the producer command at F1; W06's budget checker consumes this
shape without importing build internals.
