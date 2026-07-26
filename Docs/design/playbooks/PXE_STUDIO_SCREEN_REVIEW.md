# PXE Studio screen review playbook

For every screen, record:

1. User objective and one primary action.
2. Source of every displayed value: helper snapshot, app-local setting, deterministic fixture, derived value, or placeholder.
3. Default, loading, empty, active, degraded, failed, and recovery states.
4. Selection model, keyboard path, context menu, focus order, and destructive consequences.
5. Hierarchy: one screen title, compact sections, important blockers before decorative content.
6. Native fidelity: prefer List, Table, Form, toolbar, inspector, sheet, alert, and Settings conventions.
7. Density at 900×620, 1,180×720, 1,420×880, 1,920×1,080, and full screen.
8. Light/dark, Reduce Motion, Reduce Transparency, Increase Contrast, and large-text behavior.
9. VoiceOver names, values, grouping, selection, and non-colour status cues.
10. Contract honesty: unavailable capability is disabled, explained, and never simulated in production.

Reject a screen when its primary action is ambiguous, a blocker is hidden, selection depends on colour, content clips at minimum size, or a fixture is presented as live production data.

