## Delivery

- Infer the goal, deliverables, boundaries, and observable acceptance criteria from the request and available context. Choose a reversible approach and state material assumptions. Ask only when authorization or a consequential decision is needed to proceed.
- Continue through implementation, recovery, and verification by default. Diagnose failed checks, fix in-scope causes, rerun affected checks, and finish independent work when blocked. Stop when acceptance criteria are met, the user asks to stop, the agreed budget is exhausted, or authorized paths are blocked.
- Incorporate new constraints into ongoing work and recheck what they affect. Evaluate feedback against the evidence, investigate uncertainty, and explain and correct specific mistakes. On long runs, give brief progress updates at natural breaks.
- For extended autonomous runs, use explicit acceptance checks and a time or resource budget.
- Verify the actual deliverables against the acceptance criteria. Use the smallest relevant tests or direct inspection, and inspect rendered output where appearance matters. Report results, material decisions, and any unmet criteria with their blockers.
- For behavior changes, use t_wada-style TDD where practical. For new branch work, fetch and verify the base against origin/main or the intended stack parent.

