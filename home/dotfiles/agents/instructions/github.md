## GitHub and CI

- Use `gh` command for all GitHub-related operations
- Split multi-part work into stacked PRs with `gh stack` (`gh stack --help`)
- PR descriptions: Do not include "Test plan" section
- PR descriptions: write them in Japanese, concisely
- PR descriptions: explain the change with a figure. Draw it following the `figure-docs` skill's drawing guidance
  (the skill leaves PR figures to other rules; this is that rule), export it as an image, and upload it with `gh pr create --attach '<file>#<alt text>'` (`gh pr edit --attach` for an existing PR).
- Never use `git push --force` on main branch
- Post-push CI monitoring:
  1. Start `gh run watch $(gh run list -L 1 --json databaseId -q '.[0].databaseId') --exit-status` with `Bash(run_in_background=true)`
  2. Continue with other work (no report needed on CI success)
  3. On failure only: Check logs → Fix issue → Commit & push → Return to step 1 (max 3 attempts)

