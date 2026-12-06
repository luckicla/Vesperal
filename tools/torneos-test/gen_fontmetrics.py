#!/usr/bin/env python3
"""Genera fontmetrics.lua con los anchos de letra de las fuentes del juego (para la réplica visual sin LÖVE).
Uso: python3 tools/torneos-test/gen_fontmetrics.py"""
import os
from fontTools.ttLib import TTFont

here = os.path.dirname(os.path.abspath(__file__))
fonts = os.path.join(here, "..", "..", "game", "fonts")
out = ["-- Generado por gen_fontmetrics.py: avance de cada carácter (fracción del em) y altura de línea de las fuentes.", "return {"]
for name in sorted(os.listdir(fonts)):
    if not name.endswith(".ttf"):
        continue
    f = TTFont(os.path.join(fonts, name))
    upm = f["head"].unitsPerEm
    cmap = f.getBestCmap()
    hmtx = f["hmtx"]
    hh = f["hhea"]
    asc, desc = hh.ascent / upm, -hh.descent / upm
    gap = hh.lineGap / upm
    adv = []
    cps = list(range(32, 0x180)) + [0x2013, 0x2014, 0x2022, 0x2026, 0xB7, 0x2192, 0x2190]
    for cp in cps:
        g = cmap.get(cp)
        if g is None:
            continue
        adv.append("[%d]=%.4f" % (cp, hmtx[g][0] / upm))
    out.append('  ["%s"] = {asc=%.4f, desc=%.4f, gap=%.4f, adv={%s}},' % (name, asc, desc, gap, ",".join(adv)))
out.append("}")
open(os.path.join(here, "fontmetrics.lua"), "w").write("\n".join(out) + "\n")
print("ok")
