# BB Quest - rename the OneForAll host's global identifiers to BB Quest's own.
# SPDX-License-Identifier: GPL-3.0-only
#
# BB Quest is a fork of OneForAll_Forever (GPL-3.0-or-later). WoW loads a saved-variables file per addon folder,
# and globals (saved variables, frame names, slash commands, key bindings) are shared by every addon. If BB Quest
# kept OneForAll's global names, running both would let one addon's data overwrite the other's. This script renames
# those globals in the fork. It is idempotent and only touches the identifiers listed below, so it can be re-run
# after merging a new upstream OneForAll release (docs/BBQUEST_UPSTREAM.md).
#
# Usage: python tools/fork/rename_host.py [addon_dir]      (default: BBQuest)
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
ADDON = os.path.join(ROOT, sys.argv[1] if len(sys.argv) > 1 else "BBQuest")

# (pattern, replacement) applied in order to .lua / .xml files. Word-bounded so other names are left alone.
RULES = [
    (re.compile(r"\bOneForAllCharDB\b"), "BBQuestCharDB"),
    (re.compile(r"\bOneForAllDB\b"), "BBQuestDB"),
    # named frames and other global names built from string literals: "OneForAllFrame" -> "BBQuestFrame"
    (re.compile(r"\"OneForAll(?=[A-Za-z_])"), "\"BBQuest"),
    (re.compile(r"\bOneForAll_(Binding|ToggleChat)\b"), r"BBQuest_\1"),
    (re.compile(r"(?<![A-Za-z])ONEFORALL"), "BBQUEST"),
    # the addon's own metadata / LibDBIcon registration / memory lookup use the folder name
    (re.compile(r"GetAddOnMetadata\(\"OneForAll\""), "GetAddOnMetadata(\"BBQuest\""),
    (re.compile(r"GetAddOnMetadata and GetAddOnMetadata\(\"OneForAll\""), "GetAddOnMetadata and GetAddOnMetadata(\"BBQuest\""),
    (re.compile(r"get\(\"OneForAll\"\)"), "get(\"BBQuest\")"),
    (re.compile(r"(GetMinimapButton|NewDataObject)\(\"OneForAll\""), r'\1("BBQuest"'),
    (re.compile(r"(LDBI\.Register, LDBI|ldbi\.Hide, ldbi|ldbi\.Show or ldbi\.Hide, ldbi), \"OneForAll\""), r'\1, "BBQuest"'),
    (re.compile(r"name ~= \"OneForAll\""), "name ~= \"BBQuest\""),
    (re.compile(r"AddOns\\\\OneForAll\\\\"), r"AddOns\\\\BBQuest\\\\"),
    # the version check compares release numbers: BB Quest has its own numbering and channel
    (re.compile(r"local PREFIX = \"OFAVER\""), "local PREFIX = \"BBQVER\""),
]
SLASH_OLD = re.compile(r"SLASH_BBQUEST\d = \"[^\"]*\"\r?\n")


def main():
    changed = 0
    for dirpath, dirs, files in os.walk(ADDON):
        # BB Quest's own module refers to OneForAll's names on purpose (the import); never rewrite it
        dirs[:] = [d for d in dirs if d != "Completionist"]
        for fn in files:
            if not fn.endswith((".lua", ".xml")):
                continue
            path = os.path.join(dirpath, fn)
            with open(path, encoding="utf-8", newline="") as f:
                src = f.read()
            out = src
            for pat, rep in RULES:
                out = pat.sub(rep, out)
            if fn == "Core.lua" and "SLASH_BBQUEST1" in out:
                # one block of slash names: /bbq and /bbquest only (OneForAll keeps /ofa when both are installed)
                block = SLASH_OLD.findall(out)
                nl = "\r\n" if block and block[0].endswith("\r\n") else "\n"
                want = ['SLASH_BBQUEST1 = "/bbquest"' + nl, 'SLASH_BBQUEST2 = "/bbq"' + nl]
                if block and block != want:
                    first = out.index(block[0])
                    for line in block:
                        out = out.replace(line, "", 1)
                    out = out[:first] + "".join(want) + out[first:]
            if out != src:
                with open(path, "w", encoding="utf-8", newline="") as f:
                    f.write(out)
                changed += 1
    print(f"rename_host: {changed} files changed under {ADDON}")


if __name__ == "__main__":
    main()
