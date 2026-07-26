# PXE Studio visual-regression playbook

## Deterministic fixture rules

- Use the inert local adapter only; never install/register the helper or start listeners.
- Select fixture state through launch environment and fixed IDs/times.
- Disable uncontrolled animation and avoid `Date.now` in captured labels.
- Record appearance, contrast, transparency, window size, destination, selection, and fixture state in the filename or manifest.

## Required matrix

Capture dark/light; offline/starting/online/degraded; empty/populated library; one/multiple image selection; active/failed operation; no/active/failed client; diagnostics passed/blocked; minimum/standard/ultrawide; Reduce Transparency; Increase Contrast.

## Capture procedure

1. Build the current UI target and launch with `PXE_STUDIO_DEMO_MODE=1` plus the requested fixture variables.
2. Set the exact window size and destination; wait for a stable frame.
3. Capture the app window only into an external artifact directory.
4. Open the saved PNG and reject blank, cropped, wrong-state, or transient frames.
5. Compare reference and candidate at identical viewport/state; inspect title scale, padding, density, truncation, separators, radii, selection, contrast, and inspector behavior.
6. Fix visible regressions, rebuild, and recapture.

Generated captures stay outside tracked production resources. The audit document records the external artifact root and known capture limitations.
