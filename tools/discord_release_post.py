"""The #announcements post for a release, as a Discord webhook payload (JSON on stdout).

SPDX-License-Identifier: GPL-3.0-only

Used by .github/workflows/discord.yml. Reads the GitHub release as JSON on stdin (gh release view --json
tagName,publishedAt,body) and writes the same post that was made by hand for 0.9.3: the version and date, the role
ping, "What's new" (the release notes), the three download links and where to report problems.

    python tools/discord_release_post.py --role 123 --bugs 456 < release.json

--role: the BB's Tour Guide role id (pinged; nothing else may be pinged). --bugs: the #bug-reports channel id (a
clickable channel link; plain "#bug-reports" without it). Discord allows 2000 characters per message: long notes are
cut at a whole line and point to the GitHub release.
"""
import argparse
import json
import sys

LIMIT = 2000
REPO = "GREYsaurus/BBQuest"
CURSEFORGE = "https://www.curseforge.com/wow/addons/bb-quest"
WOWINTERFACE = "https://www.wowinterface.com/downloads/info27336-BBsTourGuide.html"
# who the post comes from: the addon's name and the server icon (media/discord), whatever the webhook is called
POSTER = "BB's Tour Guide"
AVATAR = f"https://raw.githubusercontent.com/{REPO}/bbquest/media/discord/greys-addons-icon-512.png"


def build(release, role=None, bugs=None):
    tag = release["tagName"]
    version = tag[1:] if tag.startswith("v") else tag
    date = (release.get("publishedAt") or "")[:10]
    gh = f"https://github.com/{REPO}/releases/tag/{tag}"
    head = f"## BB's Tour Guide {version}" + (f" · {date}" if date else "")
    if role:
        head += f"\n<@&{role}>"
    bug = f"<#{bugs}>" if bugs else "#bug-reports"
    tail = ("\n\n**Get it:** CurseForge · WoWInterface · GitHub (links below). Requires QuestieDB and TomTom.\n"
            f"{CURSEFORGE}\n{WOWINTERFACE}\n{gh}\n\n"
            f"Found a problem? Post it in {bug}: click the bug icon on the next-step frame and paste the text.")
    notes = (release.get("body") or "").replace("\r\n", "\n").strip()
    if not notes.startswith("**"):
        notes = "**What's new**\n" + notes
    room = LIMIT - len(head) - len(tail) - 2
    if len(notes) > room:
        more = f"\n… more in the release notes: {gh}"
        lines, kept = notes.split("\n"), []
        for line in lines:
            if len("\n".join(kept + [line])) + len(more) > room:
                break
            kept.append(line)
        notes = "\n".join(kept) + more
    content = head + "\n\n" + notes + tail
    return {
        "username": POSTER,
        "avatar_url": AVATAR,
        "content": content,
        "allowed_mentions": {"parse": [], "roles": [str(role)] if role else []},
        "flags": 4,  # no link previews: three download links would make three big cards
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--role")
    ap.add_argument("--bugs")
    a = ap.parse_args()
    release = json.load(sys.stdin)
    json.dump(build(release, a.role or None, a.bugs or None), sys.stdout, ensure_ascii=False)


if __name__ == "__main__":
    main()
