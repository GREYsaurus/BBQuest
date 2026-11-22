"""Points BBQuest.toc at BB Quest (title, license, saved variables, completionist files). Idempotent.

Run from the repository root: python tools/fork/update_toc.py
"""
from pathlib import Path

B = "\\"
TOC = Path(__file__).resolve().parents[2] / "BBQuest" / "BBQuest.toc"

REPLACE = {
    "## Title: OneForAll": "## Title: BB Quest",
    "## Notes: All-in-one WoW Forever companion:": "## Notes: Quest-completionist companion for WoW Forever (fork of OneForAll): every eligible quest, routed lower levels first and by shared work; plus",
    "## Author: Smoergi": "## Author: BB Quest contributors; OneForAll by Smoergi; completionist logic adapted from Questwarden by GREYsaurus",
    "## X-License: GPL-3.0-or-later": "## X-License: GPL-3.0-only",
    "## Version: 6.2.13": "## Version: 0.1.0-alpha.1\n## X-Upstream: OneForAll 6.2.13 (7e1466f), Questwarden 0fa8ef0",
    "## IconTexture: Interface" + B + "AddOns" + B + "OneForAll" + B: "## IconTexture: Interface" + B + "AddOns" + B + "BBQuest" + B,
    "## OptionalDeps: Baganator\n": "## OptionalDeps: Baganator, OneForAll, Questwarden, QuestieDB, TomTom\n",
    "## OptionalDeps: Baganator, OneForAll, Questwarden, TomTom\n": "## OptionalDeps: Baganator, OneForAll, Questwarden, QuestieDB, TomTom\n",
    "## SavedVariables: OneForAllDB, ForeverCompanionDB, ForeverLibraryTrackerDB": "## SavedVariables: BBQuestDB",
    "## SavedVariablesPerCharacter: OneForAllCharDB, ForeverCompanionCharDB": "## SavedVariablesPerCharacter: BBQuestCharDB",
}
CORE = ["Schema", "Util", "Model", "Geo", "Progress", "Eligibility", "Objectives", "Cluster", "Score", "Planner", "Summary", "Store", "QuestieSource"]
FILES = (["Completionist" + B + "Core" + B + f + ".lua" for f in CORE]
         + ["Completionist" + B + "Data" + B + "ForeverOverrides.lua", "Completionist" + B + "Runtime.lua"]
         + ["Completionist" + B + "UI" + B + f + ".lua" for f in ("MapPins", "NextAction", "QuestPanel")])


def main():
    s = TOC.read_text(encoding="utf-8").replace("\r\n", "\n")
    for a, b in REPLACE.items():
        if a in s:
            s = s.replace(a, b, 1)
    if FILES[0] not in s:
        s = s.rstrip("\n") + "\n" + "\n".join(FILES) + "\n"
    prev = None
    for f in FILES:  # a file added in a later version goes right after the one listed before it
        if f not in s:
            s = s.replace(prev + "\n", prev + "\n" + f + "\n", 1)
        prev = f
    TOC.write_bytes(s.replace("\n", "\r\n").encode("utf-8"))
    print("updated", TOC)


if __name__ == "__main__":
    main()
