---
name: handover-prompts-spec-not-code
description: "In orchestrator and orchestrator-with-handover worker prompts, give detailed specs and short examples, never full source code"
metadata:
  type: feedback
---

When writing worker prompts (handover or orchestrator-run CLI workers like codex), give a detailed spec: signatures, types, behavior, edge cases, verified API facts, and short snippets only for tricky lines. Never paste full file contents for the worker to copy, and do not write and test the whole implementation in a scratchpad first.

**Why:** The user uses the orchestrator to save tokens. If the boss writes all the code, the worker adds nothing and the boss spends the tokens anyway.

**How to apply:** Spend boss effort on reading the code, verifying stdlib APIs, and making design decisions. Small API probes are fine; full implementations are not. Let the worker write the code and tests, then review the real diff and run the checks.
