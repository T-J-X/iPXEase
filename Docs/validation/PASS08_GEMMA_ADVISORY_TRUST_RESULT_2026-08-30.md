# Pass 08 Gemma advisory trust result — 2026-08-30

**Disposition:** `PASS` for the advisory-only trust boundary. Gemma remains an
optional, bounded, non-authoritative enrichment tier. Gemma 4 migration or
model-quality qualification was not requested and remains `NOT_EVALUATED`.

## Production composition

The production daemon already injects a `CoreMLGemmaEvidenceClassifier` whose
payload is located and hash-verified by `GemmaModelLocator`. Pass 08 closed the
matching in-process composition gap by injecting the same production
classifier into `InProcessStudioService`:

```swift
failureInsightSource: CoreMLGemmaEvidenceClassifier(
    locator: GemmaModelLocator(bundle: Bundle.main)
)
```

The in-process path is therefore no longer a silent deterministic-only variant
when a valid bundled payload is present. If the payload is absent or invalid,
both compositions remain deliberately deterministic-only.

## Accepted authority boundary

1. Deterministic parser, mounted-media, catalog, profile, and host evidence
   always wins. The model cannot overwrite an established family,
   architecture, boot mode, kernel argument, readiness, or failure fact.
2. Model output is decoded from a bounded JSON contract, then independently
   validated. Unknown families, out-of-range candidate indices, fake evidence,
   unsafe kernel arguments, unsupported boot modes, oversized text, and
   incompatible suggestions are rejected or pruned.
3. Gemma may fill only fields left unresolved by deterministic analysis. A
   compatible high-confidence recipe suggestion remains a recommendation; the
   binding recipe fields remain unset until deterministic and explicit trust
   work completes.
4. The host computes the review disposition. The model cannot mark media
   Ready, accept or revoke qualification evidence, accept a campaign, activate
   or roll back a recipe pack, publish a route, weaken Secure Boot, or alter the
   protected Windows SMB transaction.
5. Payload absence returns no advisory result without touching the engine.
   Payload tamper, malformed manifest, unsafe component path, model failure, or
   invalid output fails back to deterministic truth; admission itself does not
   fail merely because the advisory tier is unavailable.
6. Cache keys bind the evidence fingerprint, prompt/scanner/policy versions,
   and exact model-tree identity. A changed ISO bundle or model identity cannot
   reuse another verdict.
7. Failure insights remain structured, bounded, and durable only as advisory
   session metadata. They do not become network or publication authority.

## Verification

- 42 focused Gemma classifier, locator, tokenizer, decoder, merge, adversarial,
  cache, and session-insight tests passed.
- 10 focused in-process Studio service tests passed after the production
  classifier wiring change.
- `swift test --no-parallel` completed for the full package with exit code 0.

No model confidence, generated wording, or cached verdict was used to change
the Pass 08 Secure Boot outcome or to manufacture qualification evidence.

