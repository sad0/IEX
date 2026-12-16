"""Static scan of mod source trees: what each mod needs from EEex, compared with what IEX provides.

Usage: python -I scan_mods.py <out.md> <mod folder> [<mod folder> ...]
       python -I scan_mods.py --api-json <out.json>   (what IEX provides, for mod managers)

For every mod folder (any layout: .lua, .menu, .tp2/.tpa/.tph, .baf/.d), reports:
  - EEex_* names used (functions, tables, listeners) and which ones IEX does not define yet
  - methods called on engine objects (obj:method(...)) that look engine-bound (lowercase camelCase)
  - engine fields read (.m_xxx) and whether the IEX type descriptions know the field name
  - EEex opcodes 400-409 used in WeiDU code (opcode = 40x / match_opcode = 40x)
  - "hard" usage that a Lua-API reimplementation cannot cover: x64 asm / hooks / labels / raw writes
Names are matched textually, so the report is a guide, not a proof (dynamic names are missed).
"""
import collections
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
LUA_EXT = {'.lua', '.menu'}
WEIDU_EXT = {'.tp2', '.tpa', '.tph', '.tpp', '.baf', '.d'}

# A match ending with '_' is the prefix of a name built at runtime ("EEex_Menu_" .. x): not a name, skipped.
# rules_version 5: a match followed by a file extension or a path separator is a file or folder name (EEex_Actionbar.lua,
# EEex_scripts/...), probed by tp2 code: not an API name (mod managers patch those probes, see patch_mod.py).
# rules_version 6: a name that is a whole ~...~ string (`COPY ~x/runtime~ ~EEex_scripts~`) is a folder or file too.
RX_EEEX = re.compile(r'\b(?!(?<=~)EEex_[A-Za-z0-9_]*[A-Za-z0-9]~)(EEex_[A-Za-z0-9_]*[A-Za-z0-9])\b'
                     r'(?!\.(?i:lua|menu|dll|db|exe|ids|2da|tp2)\b|[/\\])')
RX_METHOD = re.compile(r'[\w\]\)]\s*:\s*([a-z][A-Za-z0-9]+)\s*\(')
RX_FIELD = re.compile(r'\.(m_[A-Za-z0-9_]+)')
RX_OPCODE = re.compile(r'\b(?:opcode|match_opcode|effectID)\s*=\s*(40\d)\b', re.I)
# rules_version 7: hard = x64 code IEX does not run (hooks, JIT, the asm builders of hook requests).
HARD = re.compile(r'\bEEex_(?:JIT\w*|Hook\w*|FlattenTable|GenLuaCall)\b')
# rules_version 7: raw engine memory, labels and code protection. IEX provides them (src/core/lua_memory.cpp: reads,
# writes, EEex_Malloc, EEex_Memcpy, EEex_AllocNear, EEex_Label = engine symbols, code protection) at the addresses of
# the exe the game runs, as EEex does: reported (bound to one exe), not a verdict.
RAW = re.compile(r'\bEEex_(?:Label|WriteU?\d+|Write(?:Pointer|Ptr|String|Byte|Word|DWord)\w*|'
                 r'DisableCodeProtection|EnableCodeProtection|AllocNear|Malloc|Memcpy)\b')
# Both (the inventory of tools/compat/inventory.py lists them together).
HARD_OR_RAW = re.compile(r'(?:' + HARD.pattern + r')|(?:' + RAW.pattern + r')')
# rules_version 7: legacy EEex (v0.x, game 2.5, 32-bit) assembly macros (`!push_ebp`, `!add_esp_byte`, `!mov_eax`).
# A Lua file with one is x86 code for the 32-bit games: no extender of the 2.6+ x64 games loads or runs it (Olvyn's
# EEex_Pro.lua), so it is not scanned for API use.
RX_LEGACY_X86 = re.compile(r'!\w*?_e(?:[abcd]x|[sd]i|[sb]p)(?:_\w+)?\b')
# rules_version 6: a quoted label in a Lua file ('SAF-PointBlank-Hit', "MOFS-WeaponClassCheck").
RX_LABEL_STR = re.compile(r'''['"]([A-Za-z][A-Za-z0-9]*-[A-Za-z0-9_:()\-]+)['"]''')
RX_JIT = re.compile(r'EEex_JIT\w*')
LUA_METHODS_BUILTIN = {'format', 'gsub', 'match', 'gmatch', 'find', 'sub', 'upper', 'lower', 'len', 'rep', 'byte',
                       'reverse', 'insert', 'remove', 'concat', 'sort', 'unpack', 'pack', 'close', 'read', 'write',
                       'lines', 'seek', 'char'}


def iex_defined():
    names = set()
    for f in (ROOT / 'lua').glob('*.lua'):
        if f.name == 'IEX_EEexNames.lua':  # rules_version 6: the list of EEex's names (stand-ins), not definitions
            continue
        text = f.read_text(encoding='latin-1')
        names |= set(re.findall(r'^\s*(?:function\s+)?(EEex_\w+)\s*=', text, re.M))
        names |= set(re.findall(r'function\s+(EEex_\w+)', text))
        names |= set(re.findall(r'function\s+\w+[.:](\w+)\s*\(', text))  # methods (CGameSprite.getName)
        names |= set(re.findall(r'^\s*\w+\.(\w+)\s*=\s*EEex_\w+', text, re.M))  # CGameSprite.getX = EEex_...
        # Names built in a loop: for name, x in pairs(T) do _G['EEex_Prefix_' .. name] = ... (keys of T)
        for table, prefix in re.findall(r"for\s+name,\s*\w+\s+in\s+pairs\((\w+)\)\s+do\s+_G\['(EEex_\w+)'\s*\.\.\s*name\]",
                                        text):
            body = re.search(r'\b' + table + r'\s*=\s*\{(.*?)\n\}', text, re.S)
            if body:
                names |= {prefix + key for key in re.findall(r'\b(\w+)\s*=', body.group(1))}
        # Methods added in a loop from a table: for name, fn in pairs(methods) do CGameSprite[name] = fn
        # (and the ...Iterator spelling of ...Itr names).
        for table in re.findall(r'for\s+name,\s*\w+\s+in\s+pairs\((\w+)\)\s+do\s+CGame\w+\[name\]', text):
            body = re.search(r'\b' + table + r'\s*=\s*\{(.*?)\n\s*\}', text, re.S)
            if body:
                keys = re.findall(r'\b(\w+)\s*=', body.group(1))
                names |= set(keys) | {re.sub(r'Itr$', 'Iterator', k) for k in keys}
    for f in (ROOT / 'src').rglob('*.cpp'):  # EEex functions registered from C++ (raw memory API, EEex_DoFile...)
        text = f.read_text(encoding='latin-1')
        names |= set(re.findall(r'\bRegister\(L,\s*"(EEex_\w+)"', text))
        names |= set(re.findall(r'\bsetglobal\(L,\s*"(EEex_\w+)"', text))  # rules_version 6
    return names


def iex_routed_labels():
    """rules_version 6: InfinityLoader.db labels whose EEex_Hook* requests IEX routes to a native hook point
    (IEX_LoaderLabels in lua/IEX_HookRequests.lua: Skills and Abilities' MOFS-* / SAF-*, morpheus-tweaks' MO-*)."""
    path = ROOT / 'lua' / 'IEX_HookRequests.lua'
    if not path.exists():
        return set()
    text = path.read_text(encoding='latin-1')
    body = re.search(r'IEX_LoaderLabels\s*=\s*IEX_LoaderLabels\s+or\s*\{(.*?)\n\}', text, re.S)
    return set(re.findall(r"^\s*\['([^']+)'\]\s*=\s*\{", body.group(1), re.M)) if body else set()


def eeex_own_names():
    """rules_version 7: the EEex_* names EEex itself defines (lua/IEX_EEexNames.lua, measured under EEex, plus
    tools/compat/eeex_names_extra.txt, read from EEex's source). A name the mod uses that is in neither IEX nor this
    list is undefined under EEex too (legacy EEex v0.x API, another mod's helper): not an IEX gap."""
    names = set()
    path = ROOT / 'lua' / 'IEX_EEexNames.lua'
    if path.exists():
        names |= set(re.findall(r'\b(EEex_\w+)=1', path.read_text(encoding='latin-1')))
    extra = ROOT / 'tools' / 'compat' / 'eeex_names_extra.txt'
    if extra.exists():
        names |= {l.strip() for l in extra.read_text(encoding='utf-8').splitlines() if l.strip() and not l.startswith('#')}
    return names


def iex_script_names():
    """Script-level EEex names IEX adds through IDS entries in weidu/IEX/IEX.tp2 (actions, triggers, objects such as
    EEex_LuaTrigger, EEex_LuaAction, EEex_LuaObject, EEex_Target): provided when used in WeiDU-side files (.baf/.d
    and the scripts tp2 code compiles), not as Lua functions."""
    tp2 = ROOT / 'weidu' / 'IEX' / 'IEX.tp2'
    return set(RX_EEEX.findall(tp2.read_text(encoding='latin-1'))) if tp2.exists() else set()


# A mod defining an EEex_ name itself (its own helper, or a fallback for old EEex versions) does not need it from
# the extender (rules_version 5).
RX_SELF_DEF = re.compile(r'(?:\bfunction\s+(EEex_\w+)|^\s*(?:local\s+)?(EEex_\w+)\s*=(?!=))', re.M)


TEST_DIRS = {'test', 'tests', 'spec', 'specs', 'mock', 'mocks'}


def self_defined(folder):
    """EEex_ names the mod defines itself. Test folders are skipped (their mocks stub the real API), and so are
    guarded fallbacks (EEex_X = EEex_X or ...), which still use the extender's version when it exists."""
    names = set()
    for path in folder.rglob('*'):
        if path.is_file() and path.suffix.lower() in LUA_EXT | WEIDU_EXT and not TEST_DIRS & {part.lower() for part in path.relative_to(folder).parts[:-1]}:
            text = read_code(path)
            if legacy_x86(path, text):  # rules_version 7: never runs, defines nothing
                continue
            for m in RX_SELF_DEF.finditer(text):
                name = m.group(1) or m.group(2)
                if not re.match(r'\s*' + name + r'\s+or\b', text[m.end():m.end() + 80]):
                    names.add(name)
    return names


def iex_fields():
    fields = set()
    for f in (ROOT / 'engine').glob('*.iexd'):
        for line in f.read_text(encoding='utf-8').splitlines():
            if line.startswith('field '):
                fields.add(line.split()[1])
    return fields


def iex_features():
    """Capability flags IEX provides (IEX_Features.<name>), as documented in docs/API_SPEC.md and docs/FRAMERATE.md. A flag can still be
    false at runtime (e.g. a site already patched by another mod): mods test the Lua value."""
    found = set()
    for doc in ('API_SPEC.md', 'FRAMERATE.md'):
        path = ROOT / 'docs' / doc
        if not path.exists():
            continue
        text = path.read_text(encoding='utf-8')
        # Every documented flag, in tables or in text (`IEX_Features.stickHooks` = ...).
        found.update(re.findall(r'`IEX_Features\.(\w+)', text))
        for row in re.findall(r'^\|\s*(`IEX_Features\.[^|]*)\|', text, re.M):
            # A table of sub-flags: `IEX_Features.nativeHooks` = `{ keepAmmo, groundMoveClick, ... }`
            sub = re.match(r'`IEX_Features\.(\w+)`\s*=\s*`\{([^}]*)\}`', row)
            if sub:
                found.update(sub.group(1) + '.' + n.strip() for n in sub.group(2).split(',') if n.strip())
                continue
            # Several flags in one cell: `IEX_Features.sadoAmmo`, `sadoAttackMove`, ...
            found.update(re.findall(r'`(\w+)`', row))
    # Hook points (docs/NATIVE_HOOK_POINTS.md): IEX_Features.nativeHooks[point] has one entry per point of the
    # registry, src/core/hook_points.cpp kPoints ({"name", "category", Kind::..., ...}).
    path = ROOT / 'src' / 'core' / 'hook_points.cpp'
    if path.exists():
        text = path.read_text(encoding='utf-8')
        found.update('nativeHooks.' + name for name in re.findall(r'\{"(\w+)",\s*"\w+",\s*Kind::', text))
    return found


RX_LUA_STRIP = re.compile(r'--\[(=*)\[.*?\]\1\]|--[^\n]*|\[(=*)\[.*?\]\2\]|"(?:\\.|[^"\\\n])*"|' + r"'(?:\\.|[^'\\\n])*'",
                          re.S)


def lua_code(text):
    """Lua text without comments and string literals (approximate): a script name such as EEex_LuaTrigger inside a
    script string or a comment is not a Lua call."""
    return RX_LUA_STRIP.sub(' ', text)


# Comments (rules_version 5): commented-out code does not count. Strings are kept (they can hold Lua or script
# code); a comment marker inside a string is not a comment.
RX_LUA_COMMENT = re.compile(r'"(?:\\.|[^"\\\n])*"|' + r"'(?:\\.|[^'\\\n])*'" +
                            r'|\[(=*)\[.*?\]\1\]|(--\[(=*)\[.*?\]\3\]|--[^\n]*)', re.S)
RX_WEIDU_COMMENT = re.compile(r'~~~~~.*?~~~~~|~[^~]*~|"[^"]*"|(/\*.*?\*/|//[^\n]*)', re.S)


def strip_comments(text, ext):
    rx = RX_LUA_COMMENT if ext in LUA_EXT else RX_WEIDU_COMMENT
    group = 2 if ext in LUA_EXT else 1
    return rx.sub(lambda m: ' ' if m.group(group) else m.group(0), text)


def read_code(path):
    return strip_comments(path.read_text(encoding='latin-1', errors='replace'), path.suffix.lower())


def legacy_x86(path, text):
    """rules_version 7: a Lua file of legacy EEex x86 assembly (RX_LEGACY_X86): never loaded on the 2.6+ x64 games."""
    return path.suffix.lower() in LUA_EXT and RX_LEGACY_X86.search(text) is not None


def route_hard(text, hard, routed):
    """rules_version 6: hard usage of one Lua file that names a label IEX routes (`routed`, iex_api.json
    `routed_labels`). Its hook requests (EEex_Hook*, EEex_Label, EEex_GenLuaCall, code protection...) are the IEX
    stand-ins of lua/IEX_HookRequests.lua: not hard. EEex_JIT* names there are only missing (partial): the mod
    tests its labels and turns that feature off. Returns (hard, partial) Counters and the routed names (provided: IEX
    defines some of them at runtime only). rules_version 7: raw memory is never hard (RAW)."""
    if not routed or not set(RX_LABEL_STR.findall(text)) & routed:
        return hard, collections.Counter(), set()
    keep, partial, gone = collections.Counter(), collections.Counter(), set()
    for n, c in hard.items():
        if RX_JIT.fullmatch(n):
            partial[n] += c
        else:
            gone.add(n)
    return keep, partial, gone


def scan(folder, routed=frozenset()):
    use, lua_use = collections.Counter(), collections.Counter()
    methods, fields, opcodes, hard = collections.Counter(), collections.Counter(), collections.Counter(), collections.Counter()
    jit_missing, routed_used, raw = collections.Counter(), set(), collections.Counter()
    for path in folder.rglob('*'):
        if not path.is_file():
            continue
        ext = path.suffix.lower()
        if ext not in LUA_EXT and ext not in WEIDU_EXT:
            continue
        text = read_code(path)
        if legacy_x86(path, text):
            continue
        raw.update(RAW.findall(text))
        for n in RX_EEEX.findall(text):
            use[n] += 1
        file_hard = collections.Counter(HARD.findall(text))
        if ext in LUA_EXT:
            file_hard, partial, gone = route_hard(text, file_hard, routed)
            jit_missing.update(partial)
            routed_used.update(gone)
        hard.update(file_hard)
        if ext in LUA_EXT:
            for n in RX_EEEX.findall(lua_code(text)):
                lua_use[n] += 1
            for m in RX_METHOD.findall(text):
                if m not in LUA_METHODS_BUILTIN:
                    methods[m] += 1
            for m in RX_FIELD.findall(text):
                fields[m] += 1
        else:
            for op in RX_OPCODE.findall(text):
                opcodes[op] += 1
    for n in routed_used - set(hard):
        use.pop(n, None)  # a routed hook request in every file that uses it: provided
    return use, lua_use, methods, fields, opcodes, hard, jit_missing, raw


RX_BEGIN = re.compile(r'^\s*BEGIN\b', re.M | re.I)
RX_DESIGNATED = re.compile(r'\bDESIGNATED\s+(\d+)', re.I)
RX_LABEL = re.compile(r'\bLABEL\s+[~"]([^~"]+)[~"]', re.I)
RX_PATH = re.compile(r'[~"]([^~"\r\n]+\.(?:lua|menu))[~"]', re.I)
RX_INCLUDE = re.compile(r'\b(?:INCLUDE|ACTION_INCLUDE|PATCH_INCLUDE|REINCLUDE)\s+[~"]([^~"]+)[~"]', re.I)
# rules_version 6: only a copy source can bring Lua the scan cannot see (COPY / COPY_LARGE, the folder of a
# BASH_FOR / GET_FILE_ARRAY / GET_DIRECTORY_ARRAY). COPY_EXISTING reads the game, not the mod.
RX_COPY_SRC = re.compile(r'\b(?:COPY(?:_LARGE)?|(?:ACTION_)?BASH_FOR|(?:ACTION_)?GET_(?:FILE|DIRECTORY)_ARRAY\s+\w+)'
                         r'\s+[~"]([^~"\r\n]+)[~"]', re.I)
RX_VAR = re.compile(r'%[^%~"\r\n]*%')
# rules_version 6: a component that needs another one of its tp2: `REQUIRE_COMPONENT ~x.tp2~ 500`, or
# `MOD_IS_INSTALLED ~x.tp2~ 500` in a REQUIRE_PREDICATE or a SUBCOMPONENT condition, not negated on that line.
RX_NEEDS = re.compile(r'\b(REQUIRE_COMPONENT|MOD_IS_INSTALLED)\s+[~"]([^~"]+)[~"]\s+[~"]?(\d+)\b', re.I)
RX_NEEDS_LINE = re.compile(r'\b(?:REQUIRE_PREDICATE|SUBCOMPONENT)\b', re.I)
RX_NEGATED = re.compile(r'!|\bNOT\b', re.I)


def needs(own, tp2_name):
    """rules_version 6: the components of the same tp2 a block needs."""
    out = set()
    for m in RX_NEEDS.finditer(own):
        if pathlib.PurePath(m.group(2).replace('\\', '/')).name.lower() != tp2_name.lower():
            continue
        line = own[own.rfind('\n', 0, m.start()) + 1:m.start()]
        if m.group(1).upper() == 'REQUIRE_COMPONENT' or (RX_NEEDS_LINE.search(line) and not RX_NEGATED.search(line)):
            out.add(m.group(3))
    return out
RX_IEX_DECLARED = re.compile(r'IEX/IEX\.TP2|\bIEX_[A-Z][A-Za-z]+\s*\(', re.I)


def text_stats(text, defined, known_fields, routed=frozenset(), eeex_own=frozenset()):
    """missing EEex names, unknown fields and hard matches in one Lua text. rules_version 7: a name EEex does not
    define either (`eeex_own`, when given) is not missing."""
    missing = {n for n in RX_EEEX.findall(text) if n not in defined and (not eeex_own or n in eeex_own)}
    unknown = {f for f in RX_FIELD.findall(text) if f not in known_fields}
    hard, partial, gone = route_hard(text, collections.Counter(HARD.findall(text)), routed)
    return (missing - gone) | set(partial), unknown, set(hard)


def copy_sources(block, folder, lua_files):
    """rules_version 6: the Lua files the copy sources of a block resolve to, and whether one of them is opaque.
    A source is matched against the mod's .lua / .menu files, `%variables%` as wildcards: a file path matches the
    end of a file's path, a folder path (last segment without extension) the end of the folder holding the file.
    A source made of variables only (`%BASH_FOR_FILESPEC%`) is opaque when the mod has Lua files; a source that
    matches no Lua file brings none."""
    rel = {f.relative_to(folder).as_posix().lower(): f for f in lua_files}
    found, opaque = set(), False
    for src in RX_COPY_SRC.findall(block):
        s = src.replace('\\', '/').rstrip('/').lower()
        if not RX_VAR.sub('', s).strip('/'):
            opaque = opaque or bool(lua_files)
            continue
        if '%' not in s and '.' in s.rsplit('/', 1)[-1]:
            continue  # a plain file: a .lua / .menu one is already named (RX_PATH)
        hits = source_matches(s, sorted(rel)) or source_matches(s, sorted(rel), r'/[^/]+')
        found |= {rel[h] for h in hits}
    return found, opaque


def source_matches(src, paths, tail=''):
    """rules_version 6: the paths (lowercase, `/`) a quoted WeiDU path names: `%variables%` match anything, and the
    path is matched on the end of the mod's paths, its leading folders dropped one by one until something matches
    (`skills-and-abilities/components/x/install.tpa` names `components/x/install.tpa` in the mod folder). `tail`
    is a regex added after the path (a folder's files: `/[^/]+`)."""
    parts = src.replace('\\', '/').strip('/').lower().split('/')
    for k in range(len(parts)):
        if not RX_VAR.sub('', '/'.join(parts[k:])).strip('/'):
            break  # variables only: would match anything
        body = '.*'.join(re.escape(p) for p in RX_VAR.split('/'.join(parts[k:])))
        rx = re.compile(r'(?:^|/)' + body + tail + r'$')
        hits = [p for p in paths if rx.search(p)]
        if hits:
            return hits
    return []


def include_path(inc, folder, files):
    """rules_version 6: the file an INCLUDE names, matched on the end of its path (source_matches), else on its file
    name alone."""
    rel = {p.relative_to(folder).as_posix().lower(): p for p in files}
    hits = source_matches(inc, sorted(rel))
    if hits:
        return rel[hits[0]]
    name = pathlib.PurePath(inc).name.lower()
    return next((p for p in files if p.name.lower() == name), None)


def component_blocks(folder):
    """The tp2 BEGIN blocks of a mod: (tp2 path, id, label, block text plus its includes one level deep and the
    tp2's prelude, the .lua / .menu files the block names). Shared by components() and inventory.py."""
    for tp2, comp_id, comp_label, block, _own, files in component_blocks_own(folder):
        yield tp2, comp_id, comp_label, block, files


def component_blocks_own(folder):
    """component_blocks, plus the block's own text (with its includes, without the prelude)."""
    by_name = {p.name.lower(): p for p in folder.rglob('*') if p.suffix.lower() in LUA_EXT}
    all_files = sorted(p for p in folder.rglob('*') if p.is_file())
    # rules_version 6: one tp2 per file name, the shallowest (a translation folder may carry an old copy).
    tp2s, seen = [], set()
    for tp2 in sorted((p for p in all_files if p.suffix.lower() == '.tp2'), key=lambda p: (len(p.relative_to(folder).parts), p.as_posix().lower())):
        if tp2.name.lower() not in seen:
            seen.add(tp2.name.lower())
            tp2s.append(tp2)
    def with_includes(block):
        for inc in RX_INCLUDE.findall(block):
            inc_path = include_path(inc, folder, all_files)
            if inc_path:
                block += read_code(inc_path)
        return block

    for tp2 in tp2s:
        text = read_code(tp2)
        starts = [m.start() for m in RX_BEGIN.finditer(text)] + [len(text)]
        # rules_version 6: the text before the first BEGIN (its ALWAYS block runs with every component) belongs to
        # every component; not its includes, which mostly define functions only some components call.
        prelude = text[:starts[0]]
        for i in range(len(starts) - 1):
            own = with_includes(text[starts[i]:starts[i + 1]])
            block = own + prelude
            files = {by_name[pathlib.PurePath(p).name.lower()] for p in RX_PATH.findall(block)
                     if pathlib.PurePath(p).name.lower() in by_name}
            d = RX_DESIGNATED.search(own)
            lab = RX_LABEL.search(own)
            yield tp2, d.group(1) if d else str(i), lab.group(1) if lab else '', block, own, files


def components(folder, defined, known_fields, routed=frozenset(), eeex_own=frozenset()):
    """Per-component verdicts: for each tp2 BEGIN block, the .lua/.menu files it names (directly or through one
    level of INCLUDE) are scanned. Verdict without files: unknown (a folder or %variable% source could hold Lua) or
    no_lua (= compatible); with files: unsupported (hard usage) > partial (missing names or unknown fields) >
    compatible."""
    result = []
    lua_files = [p for p in folder.rglob('*') if p.is_file() and p.suffix.lower() in LUA_EXT]
    for tp2, comp_id, comp_label, block, own, files in component_blocks_own(folder):
        extra, opaque = copy_sources(block, folder, lua_files)
        files = set(files) | extra
        missing, unknown, hard = set(), set(), set()
        for f in files:
            text = read_code(f)
            if legacy_x86(f, text):  # rules_version 7: never runs
                continue
            m, u, h = text_stats(text, defined, known_fields, routed, eeex_own)
            missing |= m
            unknown |= u
            hard |= h
        if not files:
            # No Lua file named: unknown if Lua could still come from a copy source the scan cannot resolve
            # (rules_version 6), else none at all. A block that mentions EEex is never no_lua: it may install its
            # Lua through a function call (the block itself; the prelude's EEex mentions are install tests).
            verdict = 'unknown' if (opaque or 'eeex' in own.lower()) else 'no_lua'
        else:
            verdict = 'unsupported' if hard else 'partial' if (missing or unknown) else 'compatible'
        result.append({'tp2': tp2.name, 'component': comp_id, 'label': comp_label,
                       'files': len(files), 'verdict': verdict, 'missing': sorted(missing),
                       'unknown_fields': sorted(unknown), 'hard': sorted(hard),
                       'needs': sorted(needs(own, tp2.name) - {comp_id})})
    # rules_version 6: a component that needs a worse one of its tp2 gets that verdict and its names (twice, for
    # chains of two).
    rank = {'no_lua': 0, 'compatible': 0, 'unknown': 1, 'partial': 2, 'unsupported': 3}
    for _ in range(2):
        for c in result:
            for n in c['needs']:
                d = next((x for x in result if x['tp2'] == c['tp2'] and x['component'] == n), None)
                if d and rank[d['verdict']] > rank[c['verdict']] and d['verdict'] != 'unknown':
                    c['verdict'] = d['verdict']
                    for k in ('missing', 'unknown_fields', 'hard'):
                        c[k] = sorted(set(c[k]) | set(d[k]))
    for c in result:
        del c['needs']
    return result


def declares_iex(folder):
    for path in folder.rglob('*'):
        if path.is_file() and path.suffix.lower() in LUA_EXT | WEIDU_EXT:
            if RX_IEX_DECLARED.search(path.read_text(encoding='latin-1', errors='replace')):
                return True
    return False


def label(folder):
    # Downloaded mods sit in <name>/src: name the row after the mod, not after "src".
    return folder.parent.name if folder.name.lower() == 'src' else folder.name


def main():
    if sys.argv[1] == '--api-json':
        import json
        api = {'schema': 1, 'rules_version': 7, 'version': (ROOT / 'VERSION').read_text().strip(), 'eeex_names': sorted(iex_defined()),
               'script_names': sorted(iex_script_names()), 'fields': sorted(iex_fields()), 'features': sorted(iex_features()),
               'routed_labels': sorted(iex_routed_labels()), 'eeex_own_names': sorted(eeex_own_names()),
               'hard_unsupported': 'x64 code IEX does not run: hooks / JIT not routed to a native hook point (regex HARD)'}
        pathlib.Path(sys.argv[2]).write_text(json.dumps(api, indent=1), encoding='utf-8')
        print(f"{len(api['eeex_names'])} names, {len(api['fields'])} fields -> {sys.argv[2]}")
        return
    out = pathlib.Path(sys.argv[1])
    folders = [pathlib.Path(p) for p in sys.argv[2:]]
    defined, known_fields, script_names = iex_defined(), iex_fields(), iex_script_names()
    routed = frozenset(iex_routed_labels())
    eeex_own = eeex_own_names()
    lines = ['# Mod scan: EEex usage vs IEX', '', f'IEX defines {len(defined)} EEex names/methods; '
             f'descriptions know {len(known_fields)} field names.', '',
             '| Mod | badge | EEex names | missing in IEX | fields | unknown fields | EEex opcodes | hard (x64 code) | raw memory |',
             '|---|---|---|---|---|---|---|---|---|']
    details = []
    all_missing = collections.Counter()
    mods_using = collections.defaultdict(set)  # missing name -> mods that use it
    for folder in folders:
        use, lua_use, methods, fields, opcodes, hard, jit_missing, raw = scan(folder, routed)
        own = self_defined(folder)
        # Script names (IDS) count as provided unless the name is also used from Lua files.
        missing = {n: c for n, c in use.items()
                   if n not in defined and n not in own and not (n in script_names and not lua_use[n])}
        # rules_version 7: names EEex does not define either are not an IEX gap (same result under EEex).
        not_eeex = {n: c for n, c in missing.items() if eeex_own and n not in eeex_own and not RX_JIT.fullmatch(n)}
        missing = {n: c for n, c in missing.items() if n not in not_eeex}
        for n, c in jit_missing.items():  # rules_version 6: JIT in a file IEX routes (feature turned off)
            if n not in own:
                missing[n] = missing.get(n, 0) + c
        for n in own:
            hard.pop(n, None)
            raw.pop(n, None)
        unknown = {n: c for n, c in fields.items() if n not in known_fields}
        for n, c in missing.items():
            all_missing[n] += c
            mods_using[n].add(label(folder))
        badge = 'unsupported' if hard else ('partial' if missing or unknown else 'compatible')
        lines.append(f'| {label(folder)} | {badge} | {len(use)} | {len(missing)} | {len(fields)} | {len(unknown)} | '
                     f'{", ".join(sorted(opcodes)) or "-"} | {sum(hard.values()) or "-"} | {sum(raw.values()) or "-"} |')
        details += ['', f'## {label(folder)}', '',
                    '**Missing EEex names:** ' + (', '.join(f'`{n}`({c})' for n, c in sorted(missing.items(), key=lambda x: -x[1])) or 'none'),
                    '', '**Defined by the mod itself (not needed from the extender):** ' +
                    (', '.join(f'`{n}`' for n in sorted(own & set(use))[:80]) or 'none'),
                    '', '**Unknown fields:** ' + (', '.join(f'`{n}`({c})' for n, c in sorted(unknown.items(), key=lambda x: -x[1])[:60]) or 'none'),
                    '', '**Engine-object methods called:** ' + (', '.join(f'`{n}`({c})' for n, c in methods.most_common(40)) or 'none'),
                    '', '**Hard usage:** ' + (', '.join(f'`{n}`({c})' for n, c in hard.most_common()) or 'none'),
                    '', '**Undefined under EEex too (not an IEX gap):** ' + (', '.join(f'`{n}`({c})' for n, c in sorted(not_eeex.items(), key=lambda x: -x[1])[:60]) or 'none'),
                    '', '**Raw memory (provided, bound to the exe):** ' + (', '.join(f'`{n}`({c})' for n, c in raw.most_common()) or 'none'),
                    '', '**Declares IEX support:** ' + ('yes' if declares_iex(folder) else 'no')]
        comps = components(folder, defined | own | script_names, known_fields, routed, eeex_own)
        if comps:
            counts = collections.Counter(c['verdict'] for c in comps)
            details += ['', f'**Components:** {counts["compatible"]} compatible, {counts["partial"]} partial, '
                        f'{counts["unsupported"]} unsupported, {counts["unknown"]} unknown (Lua may come from a folder or %variable% copy: '
                        f'use the mod-level result), {counts["no_lua"]} no_lua (= compatible)', '', '| tp2 | # | label | files | verdict | why |',
                        '|---|---|---|---|---|---|']
            for c in comps:
                why = ', '.join(c['hard'][:4]) or ', '.join(c['missing'][:4] + c['unknown_fields'][:2])
                details.append(f"| {c['tp2']} | {c['component']} | {c['label']} | {c['files']} | {c['verdict']} | {why} |")
    lines += ['', '## Missing EEex names across all scanned mods', '',
              ', '.join(f'`{n}`({c})' for n, c in all_missing.most_common()) or 'none']
    ranked = sorted(mods_using.items(), key=lambda x: (-len(x[1]), -all_missing[x[0]], x[0]))
    lines += ['', '## Missing EEex names ranked by number of mods', '', '| name | mods | uses | hard | used by |',
              '|---|---|---|---|---|']
    lines += [f"| `{n}` | {len(m)} | {all_missing[n]} | {'yes' if HARD.fullmatch(n) else ''} | {', '.join(sorted(m))} |"
              for n, m in ranked]
    out.write_text('\n'.join(lines + details) + '\n', encoding='utf-8')
    print(f'{len(folders)} mods scanned -> {out}; {len(all_missing)} distinct EEex names missing overall')


if __name__ == '__main__':
    main()
