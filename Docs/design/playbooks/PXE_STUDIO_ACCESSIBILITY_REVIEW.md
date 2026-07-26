# PXE Studio accessibility review playbook

## Keyboard and focus

- Traverse toolbar, sidebar, content, table/list selection, inspector, and sheets using Full Keyboard Access.
- Verify direct navigation shortcuts and Inspector toggle; do not assign conflicting commands.
- Confirm focus remains on a sensible item after filtering/removal and moves into presented sheets.
- Confirm Return activates only the default action and Escape cancels sheets/dialogs without side effects.

## VoiceOver

- Read every row as identity, state, and key value in that order.
- Announce selection, progress, error impact, and remediation.
- Hide decorative icons/lines; replace charts/topology with short data summaries.
- Confirm disabled future-contract controls have an adjacent readable explanation.

## Visual and motion

- Verify status uses symbol + label in grayscale.
- Check text, separators, focus rings, and selection with Increase Contrast.
- Check opaque replacements with Reduce Transparency.
- Check no continuous decorative animation with Reduce Motion; progress remains understandable.
- Check layouts at minimum size and with the largest practical system text setting.

## Destructive and error recovery

- Name the exact image/service/helper affected and what will be removed or interrupted.
- Provide Cancel and preserve focus/selection on cancellation.
- Errors identify what failed, why it matters, and the safest available next action.

Record manual VoiceOver/Accessibility Inspector results separately; screenshots and source review alone are not a compliance claim.

