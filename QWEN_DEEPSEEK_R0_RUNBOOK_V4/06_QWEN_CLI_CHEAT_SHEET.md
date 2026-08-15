# Qwen CLI Launcher Cheat Sheet — V4

Before every pass: `cd /Users/terry/Documents/PXE && which qwen && qwen --version`.
Record the result in the evidence manifest. Use one fresh Qwen session per pass/gate boundary.

## Pass 00
- File: `PASS_00_CURRENT_STATE_RECONCILIATION.md`
- Model: **deepseek-v4-flash**
- Effort: **high**
- Start: `qwen --approval-mode=default`
- Then: `/model deepseek-v4-flash` and `/effort high`

## Pass 01
- File: `PASS_01_Q0_PREFLIGHT_AND_HUMAN_GATE.md`
- Model: **deepseek-v4-pro**
- Effort: **high**
- Start: `QWEN_SANDBOX=false qwen --approval-mode=default`
- Then: `/model deepseek-v4-pro` and `/effort high`

## Pass 02
- File: `PASS_02_Q0_SEABIOS_PRODUCT_TRANSACTION.md`
- Model: **deepseek-v4-pro**
- Effort: **max**
- Start: `QWEN_SANDBOX=false qwen --approval-mode=default`
- Then: `/model deepseek-v4-pro` and `/effort max`

## Pass 03
- File: `PASS_03_Q0_UEFI_AND_Q1_LINUX_MANUAL.md`
- Model: **deepseek-v4-pro**
- Effort: **max**
- Start: `QWEN_SANDBOX=false qwen --approval-mode=default`
- Then: `/model deepseek-v4-pro` and `/effort max`

## Pass 04
- File: `PASS_04_LINUX_ZERO_TOUCH_PXE_INSTALL.md`
- Model: **deepseek-v4-pro**
- Effort: **max**
- Start: `QWEN_SANDBOX=false qwen --approval-mode=default`
- Then: `/model deepseek-v4-pro` and `/effort max`

## Pass 05
- File: `PASS_05_WINDOWS_Q2_NETWORK_FOUNDATION.md`
- Model: **deepseek-v4-pro**
- Effort: **max**
- Start: `QWEN_SANDBOX=false qwen --approval-mode=default`
- Then: `/model deepseek-v4-pro` and `/effort max`

## Pass 06
- File: `PASS_06_WINDOWS_ZERO_TOUCH_PXE_INSTALL.md`
- Model: **deepseek-v4-pro**
- Effort: **max**
- Start: `QWEN_SANDBOX=false qwen --approval-mode=default`
- Then: `/model deepseek-v4-pro` and `/effort max`

## Pass 07
- File: `PASS_07_CUSTOM_RECIPE_AND_SECURE_BOOT.md`
- Model: **deepseek-v4-pro**
- Effort: **high**
- Start: `qwen --approval-mode=default`
- Then: `/model deepseek-v4-pro` and `/effort high`

## Pass 08
- File: `PASS_08_PHYSICAL_IPV4_QUALIFICATION.md`
- Model: **deepseek-v4-pro**
- Effort: **max**
- Start: `QWEN_SANDBOX=false qwen --approval-mode=default`
- Then: `/model deepseek-v4-pro` and `/effort max`

## Pass 09
- File: `PASS_09_PRIVILEGED_HELPER_AND_APP_LIFECYCLE.md`
- Model: **deepseek-v4-pro**
- Effort: **max**
- Start: `QWEN_SANDBOX=false qwen --approval-mode=default`
- Then: `/model deepseek-v4-pro` and `/effort max`

## Pass 10
- File: `PASS_10_UI_LIQUID_GLASS_ACCESSIBILITY.md`
- Model: **deepseek-v4-pro**
- Effort: **high**
- Start: `qwen --approval-mode=auto-edit`
- Then: `/model deepseek-v4-pro` and `/effort high`

## Pass 11
- File: `PASS_11_RUNTIME_AND_PERFORMANCE.md`
- Model: **deepseek-v4-pro**
- Effort: **high**
- Start: `qwen --approval-mode=default`
- Then: `/model deepseek-v4-pro` and `/effort high`

## Pass 12
- File: `PASS_12_CLEAN_CURRENT_TIP_QUALIFICATION.md`
- Model: **deepseek-v4-flash**
- Effort: **high**
- Start: `qwen --approval-mode=auto-edit`
- Then: `/model deepseek-v4-flash` and `/effort high`

## Pass 13
- File: `PASS_13_PRE_SOAK_FROZEN_CANDIDATE_QUALIFICATION.md`
- Model: **deepseek-v4-pro**
- Effort: **max**
- Start: `QWEN_SANDBOX=false qwen --approval-mode=default`
- Then: `/model deepseek-v4-pro` and `/effort max`

## Pass 14
- File: `PASS_14_S39_FROZEN_SOAK.md`
- Model: **deepseek-v4-flash**
- Effort: **high**
- Start: `qwen --approval-mode=default`
- Then: `/model deepseek-v4-flash` and `/effort high`

## Pass 15
- File: `PASS_15_POST_SOAK_FINAL_AUDIT_AND_FREEZE.md`
- Model: **deepseek-v4-pro**
- Effort: **max**
- Start: `QWEN_SANDBOX=false qwen --approval-mode=default`
- Then: `/model deepseek-v4-pro` and `/effort max`

**Pass 12 must remain Auto-edit, not Auto. Never use YOLO for R0.**
