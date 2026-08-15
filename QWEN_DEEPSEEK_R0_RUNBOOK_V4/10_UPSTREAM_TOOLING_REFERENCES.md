# Upstream Tooling References — checked 2026-08-15

These references inform **how the runbook launches and constrains the tools**.
They do not override PXEase repository authority or retained product evidence.

## Qwen Code

- Approval modes:
  https://qwenlm.github.io/qwen-code-docs/en/users/features/approval-mode/
- Auto Mode:
  https://qwenlm.github.io/qwen-code-docs/en/users/features/auto-mode/
- Configuration / permissions:
  https://qwenlm.github.io/qwen-code-docs/en/users/configuration/settings/
- Sandbox:
  https://qwenlm.github.io/qwen-code-docs/en/users/features/sandbox/

V4 relies on documented support for:
- `--approval-mode` values including `default`, `auto-edit`, `auto`;
- Auto-edit approving in-workspace edits while retaining shell confirmation;
- `permissions.allow`, `permissions.ask`, `permissions.deny`;
- `deny > ask > allow` priority;
- `qwen --version`;
- `QWEN_SANDBOX` / sandbox configuration.

The actual local Qwen version remains an execution fact captured by Pass 00.

## DeepSeek

- API change log:
  https://api-docs.deepseek.com/updates/
- Chat Completions / model effort:
  https://api-docs.deepseek.com/api/create-chat-completion
- Models & Pricing:
  https://api-docs.deepseek.com/quick_start/pricing/

V4 uses the current `deepseek-v4-flash` and `deepseek-v4-pro` IDs where they are
available in the configured Qwen provider. Recheck official pricing before
funding; do not treat historical dollar examples as stable.
