## Environment

- Use `nix develop` when the project flake supplies the required tools. For missing tools, use `, <cmd>` or `nix-shell -p <pkg>`.
- Create and remove Git worktrees with `git wt`. Use `agent-browser` with system `google-chrome-stable` for automation and `zen` to open links for the user.
- Run heavy jobs on `junior` in tmux, using only required files in scratch space, matching tool versions, and spare capacity. Keep secrets and repository checkouts out of the transfer. Stop duplicate local work once the remote job starts.
- Put files that the user or a host-side worker must read under `~/src/...`.

