## GitHub

- Use `gh`. Stack dependent PRs with `gh stack`. Never force-push main.
- Write concise Japanese PR descriptions with a figure following `figure-docs`, attached with `gh pr create --attach` or `gh pr edit --attach`. Omit the Test plan section.
- After pushing, watch checks for the pushed SHA in the target repository. Diagnose failures, verify in-scope fixes locally, and recheck after pushing. Stop after at most three repair attempts and report unresolved checks.

