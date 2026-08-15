# DeepSeek API Budget and Cache Strategy — V4

## Budget policy

Do **not** treat a dollar balance in this runbook as an acceptance requirement
or as a stable price quote.

Before adding funds, recheck the current official DeepSeek Models & Pricing
page. Record the date/time and model IDs used for the estimate.

A modest initial balance is still preferable to preloading a large amount.
Increase only when retained usage shows the remaining passes need it.

## Spend strategy

Use Flash High for:
- Pass 00
- Pass 12
- Pass 14

Use Pro High where bounded:
- Pass 01
- Pass 07
- Pass 10
- Pass 11

Reserve Pro Max for:
- Pass 02
- Pass 03
- Pass 04
- Pass 05
- Pass 06
- Pass 08
- Pass 09
- Pass 13
- Pass 15

## Cache rules

DeepSeek context caching should be treated as an optimization, never evidence.

Maximize stable-prefix reuse:
1. Keep `00_STARTER_PROMPT.md` stable.
2. Keep authority documents in the repository instead of pasting them.
3. Ask the agent to read exact local paths.
4. Avoid random/timestamp material at the beginning of prompts.
5. Do not paste whole build logs when an evidence path and focused failure
   excerpt are sufficient.
6. Keep tool and skill inventory stable during a pass.
7. Use one fresh Qwen session per pass/gate boundary.
8. Record model/provider/effort and Qwen version in the evidence manifest.

## Cost alarm

If spend changes materially from the expected pattern, inspect:
- cache-hit ratio;
- repeated full repository rescans;
- repeated large-log ingestion;
- accidental retries;
- duplicated agents/subagents;
- unexpectedly verbose outputs;
- unstable tool/system prefixes.

Never weaken an acceptance or safety gate to reduce token/API cost.
