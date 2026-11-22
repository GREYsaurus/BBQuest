# BB Quest: taking upstream updates

The fork keeps its upstreams apart so each one can be updated on its own.

## OneForAll (host)

The git remotes are `upstream` (github.com/smoergi/OneForAll_Forever) and `local-oneforall` (the local clone). The
host's folder was renamed from `OneForAll/` to `BBQuest/` in a commit of its own (`407a666`).

1. `git fetch upstream` and merge the new release into a branch. Git follows the folder rename for most files; check
   new files that landed under `OneForAll/` and move them.
2. Run `python tools/fork/rename_host.py`. It renames OneForAll's globals again and is idempotent. It never touches
   `BBQuest/Completionist/`.
3. Run `python tools/fork/update_toc.py`, then re-check the TOC by hand for new upstream files.
4. Run `python tests/run.py --compile`, then the in-game checks in BBQUEST_TESTING.md.

## Questwarden (completionist logic)

The ported files name the Questwarden functions they adapt. When Questwarden changes those rules (for example
`Classify`, `Special`, or the dropper filter), port the change by hand and add a test.

## QuestieDB (data)

See BBQUEST_DATA.md, "Keeping up with QuestieDB".
