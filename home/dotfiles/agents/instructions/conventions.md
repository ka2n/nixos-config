## Working conventions

- Open links meant for me to look at with `zen`, not Chrome (`google-chrome-stable` is for automation only).
- Tell delegated workers: never amend a commit after reporting its hash; follow-ups go in a new commit.
- Never delete lab/test resources as a cleanup step. List what was created and give the removal commands.
- Before saying a past discussion is not on record, search with the `recall` skill (Japanese and English terms).
- Ask teammates questions in a public Slack channel thread, not a DM.
- Never run a CLI whose default server is production (e.g. canny) from an agent, reviews included.
  Verify with tests/build only, or point it at `127.0.0.1:1`.
- Sandbox writes under `/tmp`, `~/.cache`, `~/.config` are not visible to the host. Put files I or a
  host-side worker must read under `~/src/...`.

