"""Writes the two IEX release archives from a tools/package.sh output folder (called by package.sh).

Usage: python -I tools/package_zip.py <out dir> <version> <weidu.exe (Windows x64)> <weidu (Linux)>

  IEX-<v>-windows-x64.zip  IEX/ (no bin/linux64), SpellSlots/, setup-IEX.exe, COPYING-WeiDU, README-WeiDU.txt
  IEX-<v>-linux-x64.zip    IEX/ (no bin/win64), SpellSlots/, setup-IEX, COPYING-WeiDU, README-WeiDU.txt

setup-IEX(.exe) is WeiDU renamed: from that name WeiDU finds IEX/IEX.tp2 by itself. Unix modes are stored
(setup-IEX and iex-launch.sh stay executable after unzip on Linux).
"""
import os
import pathlib
import stat
import sys
import zipfile

ROOT = pathlib.Path(__file__).resolve().parents[1]


def add(z, path, arc, mode=None):
    info = zipfile.ZipInfo.from_file(path, arc)
    info.compress_type = zipfile.ZIP_DEFLATED
    m = mode if mode is not None else stat.S_IMODE(os.stat(path).st_mode)
    info.external_attr = (stat.S_IFREG | m) << 16
    info.create_system = 3
    with open(path, 'rb') as f:
        z.writestr(info, f.read())


def tree(out, top, skip):
    for root, dirs, files in os.walk(out / top):
        dirs.sort()
        for f in sorted(files):
            full = pathlib.Path(root) / f
            arc = full.relative_to(out).as_posix()
            if not arc.startswith(skip):
                yield full, arc


def main(out, ver, weidu_win, weidu_linux):
    out = pathlib.Path(out)
    lic = [(ROOT / 'weidu/COPYING-WeiDU', 'COPYING-WeiDU'), (ROOT / 'weidu/README-WeiDU.txt', 'README-WeiDU.txt')]
    for name, skip, setup in ((f'IEX-{ver}-windows-x64.zip', 'IEX/bin/linux64/', (weidu_win, 'setup-IEX.exe')),
                              (f'IEX-{ver}-linux-x64.zip', 'IEX/bin/win64/', (weidu_linux, 'setup-IEX'))):
        path = out / name
        path.unlink(missing_ok=True)
        with zipfile.ZipFile(path, 'w') as z:
            for top in ('IEX', 'SpellSlots'):
                for full, arc in tree(out, top, skip):
                    add(z, full, arc, 0o755 if arc.endswith('.sh') else 0o644)
            add(z, setup[0], setup[1], 0o755)
            for full, arc in lic:
                add(z, full, arc, 0o644)
            n = len(z.namelist())
        print(f'{name}: {n} files, {path.stat().st_size} bytes')


if __name__ == '__main__':
    main(*sys.argv[1:5])
