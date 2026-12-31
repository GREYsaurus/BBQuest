"""Loads an installed QuestieDB addon (baked mode) into a lupa Lua 5.1 state, for offline tests of BB Quest's live
adapter (BBQuest/Core/QuestieSource.lua).

QuestieDB reads its data from TOC metadata through C_AddOns.GetAddOnMetadata and C_EncodingUtil (base64, zlib,
CBOR). This module provides stand-ins for exactly those calls, plus the few others its files touch at load (GetLocale,
C_Seasons, CreateFrame). It is a test emulator, not the game: it proves the adapter reads QuestieDB's published API
correctly, not that QuestieDB behaves the same in the client.

The QuestieDB folder: env BBQ_QUESTIEDB, else the usual WoW Forever install path. Missing -> the test is skipped.
"""
import base64
import os
import re
import struct
import zlib
from pathlib import Path

DEFAULT_DIRS = [
    r"E:\Blizzard Games\World of Warcraft\_forever_\Interface\AddOns\QuestieDB",
    r"C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\QuestieDB",
]


def find_questiedb():
    for d in [os.environ.get("BBQ_QUESTIEDB")] + DEFAULT_DIRS:
        if d and (Path(d) / "QuestieDB_Forever.toc").exists():
            return Path(d)
    return None


# CBOR (RFC 8949), just the subset QuestieDB writes
class _Undef:
    pass


def cbor_decode(buf):
    pos = 0

    def head():
        nonlocal pos
        ib = buf[pos]
        pos += 1
        major, info = ib >> 5, ib & 31
        if info < 24:
            return major, info, info
        if info == 24:
            v = buf[pos]
            pos += 1
        elif info == 25:
            v = struct.unpack(">H", buf[pos:pos + 2])[0]
            pos += 2
        elif info == 26:
            v = struct.unpack(">I", buf[pos:pos + 4])[0]
            pos += 4
        elif info == 27:
            v = struct.unpack(">Q", buf[pos:pos + 8])[0]
            pos += 8
        elif info == 31:
            v = None  # indefinite length
        else:
            raise ValueError("bad CBOR additional info %d" % info)
        return major, info, v

    def item():
        nonlocal pos
        major, info, v = head()
        if major == 0:
            return v
        if major == 1:
            return -1 - v
        if major in (2, 3):
            if v is None:
                parts = []
                while buf[pos] != 0xFF:
                    parts.append(item())
                pos += 1
                return "".join(parts) if major == 3 else b"".join(parts)
            data = bytes(buf[pos:pos + v])
            pos += v
            # every string goes to Lua as its raw bytes (latin-1 maps bytes 1:1; UTF-8 text stays UTF-8 inside Lua)
            return data.decode("latin-1")
        if major == 4:
            out = []
            if v is None:
                while buf[pos] != 0xFF:
                    out.append(item())
                pos += 1
            else:
                for _ in range(v):
                    out.append(item())
            return out
        if major == 5:
            out = {}
            n = 0
            while (v is None and buf[pos] != 0xFF) or (v is not None and n < v):
                k = item()
                out[k] = item()
                n += 1
            if v is None:
                pos += 1
            return out
        if major == 6:
            return item()  # tags: the tagged value
        # major 7
        if info == 20:
            return False
        if info == 21:
            return True
        if info in (22, 23):
            return None if info == 22 else _Undef
        if info == 25:
            h = struct.unpack(">e", buf[pos - 2:pos])[0]
            return h
        if info == 26:
            return struct.unpack(">f", struct.pack(">I", v))[0]
        if info == 27:
            return struct.unpack(">d", struct.pack(">Q", v))[0]
        raise ValueError("unsupported CBOR simple value %d" % info)

    return item()


def install(lua, qdir):
    """Defines the client stand-ins in `lua` and loads QuestieDB; returns LibQuestieDB (or raises)."""
    g = lua.globals()
    toc = (qdir / "QuestieDB_Forever.toc").read_text(encoding="utf-8", errors="replace")
    meta, files = {}, []
    for line in toc.splitlines():
        m = re.match(r"^## ([^:]+):\s?(.*)$", line)
        if m:
            meta[m.group(1).strip()] = m.group(2).rstrip("\r")
        elif line.strip() and not line.startswith("#"):
            files.append(line.strip().replace("\\", "/"))
    lower = {k.lower(): v for k, v in meta.items()}

    def get_meta(addon, key):
        if addon != "QuestieDB":
            return None
        v = meta.get(key)
        if v is None:
            v = lower.get(str(key).lower())
        # TOC text is UTF-8; hand Lua the raw bytes (the state uses latin-1 at the boundary)
        return v.encode("utf-8").decode("latin-1") if v is not None else None

    def to_lua(v):
        if isinstance(v, list):
            t = lua.table()
            for i, x in enumerate(v, 1):
                if x is not None and x is not _Undef:
                    t[i] = to_lua(x)
            return t
        if isinstance(v, dict):
            t = lua.table()
            for k, x in v.items():
                if x is not None and x is not _Undef:
                    t[k] = to_lua(x)
            return t
        if v is _Undef:
            return None
        return v

    def b64(s):
        return base64.b64decode(s.encode("latin-1")).decode("latin-1")

    def decompress(s, method=None):
        data = s.encode("latin-1")
        for wbits in (zlib.MAX_WBITS, -zlib.MAX_WBITS, zlib.MAX_WBITS | 16):
            try:
                return zlib.decompress(data, wbits).decode("latin-1")
            except zlib.error:
                pass
        raise ValueError("cannot decompress")

    def cbor(s):
        return to_lua(cbor_decode(s.encode("latin-1")))

    g.py_qmeta, g.py_b64, g.py_decompress, g.py_cbor = get_meta, b64, decompress, cbor
    lua.execute("""
      C_AddOns = C_AddOns or {}
      C_AddOns.GetAddOnMetadata = function(a, k) return py_qmeta(a, k) end
      GetAddOnMetadata = C_AddOns.GetAddOnMetadata
      C_EncodingUtil = { DecodeBase64 = function(s) return py_b64(s) end,
                         DecompressString = function(s, m) return py_decompress(s, m) end,
                         DeserializeCBOR = function(s) return py_cbor(s) end }
      GetLocale = GetLocale or function() return 'enUS' end
      UnitFactionGroup = UnitFactionGroup or function() return 'Horde', 'Horde' end
      UnitClassBase = UnitClassBase or function() return 'WARRIOR', 1 end
      UnitClass = UnitClass or function() return 'Warrior', 'WARRIOR', 1 end
      UnitRace = UnitRace or function() return 'Orc', 'Orc', 2 end
      UnitLevel = UnitLevel or function() return 1 end
      UnitName = UnitName or function() return 'Tester' end
      GetRealmName = GetRealmName or function() return 'Realm' end
      GetBuildInfo = GetBuildInfo or function() return '1.60.1', '71037', 'Nov 1 2026', 16001 end
      IsInInstance = IsInInstance or function() return false end
      C_Seasons = C_Seasons or { GetActiveSeason = function() return nil end, HasActiveSeason = function() return false end }
      if not CreateFrame then
        local function mock() return setmetatable({}, { __index = function(t, k)
          if k:find('^Create') then return function() return mock() end end
          return function() end end }) end
        CreateFrame = function() return mock() end
        UIParent = mock()
      end
      QDB_NS = {}
    """)
    loader = lua.eval("function(src, name) local f, err = loadstring(src, '@QuestieDB/' .. name); if not f then error(err, 0) end"
                      " return f('QuestieDB', QDB_NS) end")
    for rel in files:
        loader((qdir / rel).read_text(encoding="utf-8").encode("utf-8").decode("latin-1"), rel)
    lib = g.LibQuestieDB
    if lib is None:
        raise RuntimeError("QuestieDB loaded but LibQuestieDB is missing")
    return {"version": meta.get("Version"), "commit": meta.get("X-BUILD-COMMIT"), "files": len(files)}
