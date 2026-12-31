"""Convert media/curseforge-description.md to WoWInterface BBCode (media/wowinterface-description.txt).

Handles only the Markdown the description uses: an image, ## headings, bold, inline code, links,
"- " and "1. " lists and paragraphs. A few CurseForge-only sentences are reworded for WoWInterface.
"""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "media" / "curseforge-description.md"
OUT = ROOT / "media" / "wowinterface-description.txt"

REWORD = [
    ("The CurseForge app installs the required addons for you.",
     "WoWInterface does not install them for you: get [url=https://www.wowinterface.com/downloads/info7032-TomTom.html]TomTom[/url] "
     "here and [url=https://www.curseforge.com/wow/addons/questiedb]QuestieDB[/url] from CurseForge."),
    (" (the Forever flavor on CurseForge)", ""),
    # the WoWInterface page doesn't link to itself; it links to CurseForge instead (added at the end)
    ("- **Also on WoWInterface:** [wowinterface.com/downloads/info27336]"
     "(https://www.wowinterface.com/downloads/info27336-BBsTourGuide.html)\n", ""),
]


def inline(s: str) -> str:
    s = re.sub(r"\*\*(.+?)\*\*", r"[b]\1[/b]", s)
    s = re.sub(r"`([^`]+)`", r"[font=Courier New]\1[/font]", s)
    s = re.sub(r"\[([^\]]+)\]\((https?://[^)]+)\)", r"[url=\2]\1[/url]", s)
    return s


def convert(md: str) -> str:
    for a, b in REWORD:
        md = md.replace(a, b)
    out, lst = [], None
    for line in md.splitlines():
        m_badge = re.match(r"\[!\[[^\]]*\]\((\S+)\)\]\((\S+)\)$", line)  # [![alt](image)](link): a linked image
        if m_badge:
            out.append(f"[center][url={m_badge.group(2)}][img]{m_badge.group(1)}[/img][/url][/center]")
            continue
        m_img = re.match(r"!\[[^\]]*\]\((\S+)\)", line)
        m_ul = re.match(r"- (.*)", line)
        m_ol = re.match(r"\d+\. (.*)", line)
        kind = None
        if m_ul:
            kind = "ul"
        elif m_ol:
            kind = "ol"
        if lst and kind != lst:
            out.append("[/list]")
            lst = None
        if kind and not lst:
            out.append("[list=1]" if kind == "ol" else "[list]")
            lst = kind
        if m_img:
            out.append(f"[center][img]{m_img.group(1)}[/img][/center]")
        elif line.startswith("## "):
            out.append(f"[size=4][b]{inline(line[3:])}[/b][/size]")
        elif kind:
            out.append("[*]" + inline((m_ul or m_ol).group(1)))
        else:
            out.append(inline(line))
    if lst:
        out.append("[/list]")
    text = "\n".join(out)
    text = text.replace("[b]The scenic route to every quest.[/b]",
                        "[center][size=4][b]The scenic route to every quest.[/b][/size][/center]")
    text += ("\n[b]Also on CurseForge:[/b] [url=https://www.curseforge.com/wow/addons/bb-quest]"
             "curseforge.com/wow/addons/bb-quest[/url]\n")
    return text


if __name__ == "__main__":
    OUT.write_text(convert(SRC.read_text(encoding="utf-8")), encoding="utf-8")
    print(f"wrote {OUT}")
