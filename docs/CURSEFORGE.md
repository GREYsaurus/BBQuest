# Publishing to CurseForge

BB's Tour Guide is CurseForge project **1823317** (`bb-quest`). Publishing a GitHub release uploads its zip there
automatically (`.github/workflows/curseforge.yml`, adapted from Questwarden's).

## One-time setup

1. On CurseForge for Authors, open your profile menu → **API tokens** and create a token (or reuse the one made for
   Questwarden).
2. Add it to this repository as the secret `CF_API_KEY`: GitHub → Settings → Secrets and variables → Actions → New
   repository secret, or run `gh secret set CF_API_KEY --repo GREYsaurus/BBQuest` and paste the token when asked.

Without the secret the workflow skips the upload and says why; it does not fail.

## Each release

1. Bump `## Version` in `BBQuest/BBQuest.toc`, commit, tag `v<version>` and push the tag.
   **Version numbers stay single-digit.** GitHub lists releases by tag name as text, so `beta.10` sorts below
   `beta.9`. After `-beta.9` the next version raises the middle number (`0.4.0-beta.9` → `0.5.0-beta.1`). The 0.3.0
   betas 10 and 11 predate this rule and sit lower in the list.
2. Build the zip from the tag: `git archive --format=zip -o BBQuest-<version>.zip v<version> BBQuest`.
3. Create the GitHub release with that zip attached. Mark alpha and beta versions as pre-releases.

On publish, the workflow:

* downloads `BBQuest-<version>.zip` from the release and checks that its TOC says `## Version: <version>`;
* uploads it as "BB's Tour Guide &lt;version&gt;" for game version 1.60.1 (WoW Forever), with the release notes as the
  changelog;
* sets the release type from the tag: "alpha" in the tag → Alpha, other pre-releases → Beta, normal releases → Release;
* lists QuestieDB as a required dependency, Questie and TomTom as optional.

New files go through CurseForge moderation before they are public. To upload an existing release again (for example
after adding the secret), run Actions → "Publish to CurseForge" → Run workflow with its tag.

Settings that can be overridden with repository variables: `CURSEFORGE_PROJECT_ID` (default 1823317) and
`CURSEFORGE_GAME_VERSIONS` (default `1.60.1`, comma-separated, matched by exact name).
