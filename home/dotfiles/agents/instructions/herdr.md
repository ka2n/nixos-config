## Herdr

- Use Herdr or `hc` (herdr-core) only when the user explicitly mentions either. The user's daily TUI is `herdr`, so put panes the user should see in their current herdr session and run all other workers in `hc`. This takes precedence over the herdr skill's sibling-pane default and the wiki's `workers` session.
- Read `hc --skill` before using `hc`. Start workers with `hc run --bg --name <name> --cwd <dir> <agent> "<task>"`, collect results with `hc wait <name>` and `hc read <name>`, and tell the user they can watch with `hc attach <name>`.
- When `HC_TERMINAL_ID` is unset, workers cannot report back with `hc send`. Wait on each worker by name instead.

