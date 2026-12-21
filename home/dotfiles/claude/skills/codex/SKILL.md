---
name: codex
description: Consult Codex for a second perspective on technical questions, implementation plans, or code reviews.
allowed-tools: Read, Grep, Glob, Write, Bash(codex exec --sandbox read-only:*), Bash(cat:*)
---

## Outcome

Get a read-only second opinion. Provide the goal, relevant paths or evidence, known constraints, and the questions the consultation should resolve.

```bash
codex exec --sandbox read-only - < "$QUESTION_FILE"
```

Use a unique question file when the context is multiline. For a short question, pass it directly as the prompt. Keep credentials and unrelated data out of the request. Include any local operational boundaries relevant to the task.

## Acceptance

Check the command succeeded and verify material claims against the code or other sources. Return the evidence-backed conclusions and unresolved uncertainties.
