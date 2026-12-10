#!/usr/bin/env python3
"""Importa capas «pop-out» hechas con ChatGPT.

ChatGPT devuelve la figura sobre fondo magenta (#FF00FF), redibujada y a otro tamaño. Este script:
  1. saca la silueta (todo lo que no es magenta),
  2. la busca en la ilustración original (varias escalas, correlación) para encajarla,
  3. recorta los PÍXELES ORIGINALES con esa silueta (no usa los colores de ChatGPT),
  4. guarda game/art/pop/<id>_pop.png con el mismo tamaño que el original.

Uso:
  python3 tools/pop_import.py <carpeta_o_zip_de_chatgpt> [--art game/art] [--out game/art/pop]
Los archivos de ChatGPT se llaman <id>.png (o <id>_pop.png / <id>_fullart.png); el original es
art/ilustraciones/<id>.png o art/fullart/<id>.png si el nombre termina en _fullart.
"""
import argparse, os, sys, zipfile, tempfile, re
import numpy as np
import cv2
from PIL import Image


def load_rgba(p):
    return np.array(Image.open(p).convert("RGBA")).astype(np.float32)


def silhouette(gpt):
    rgb = gpt[..., :3]
    a = gpt[..., 3]
    # distancia al magenta; los bordes rosados (antialias) también cuentan como fondo
    d = np.sqrt((rgb[..., 0] - 255) ** 2 + (rgb[..., 1] - 0) ** 2 + (rgb[..., 2] - 255) ** 2)
    pinkish = (rgb[..., 0] > 150) & (rgb[..., 2] > 150) & (rgb[..., 1] < 0.55 * np.minimum(rgb[..., 0], rgb[..., 2]))
    m = (d > 110) & ~pinkish & (a > 128)
    m = m.astype(np.uint8)
    # quita motas sueltas y rellena agujeros pequeños
    k = np.ones((3, 3), np.uint8)
    m = cv2.morphologyEx(m, cv2.MORPH_OPEN, k)
    m = cv2.morphologyEx(m, cv2.MORPH_CLOSE, k, iterations=2)
    n, lab, stats, _ = cv2.connectedComponentsWithStats(m, 8)
    if n > 1:
        big = stats[1:, cv2.CC_STAT_AREA].max()
        keep = np.zeros(n, bool)
        keep[1:] = stats[1:, cv2.CC_STAT_AREA] >= max(30, big * 0.02)
        m = keep[lab].astype(np.uint8)
    return m


def edges(gray):
    gx = cv2.Sobel(gray, cv2.CV_32F, 1, 0, ksize=3)
    gy = cv2.Sobel(gray, cv2.CV_32F, 0, 1, ksize=3)
    return cv2.magnitude(gx, gy)


def align(orig, gpt, mask):
    """Devuelve (escala, dx, dy, score): pixel gpt (x, y) -> original (x*s + dx, y*s + dy)."""
    H, W = orig.shape[:2]
    ys, xs = np.nonzero(mask)
    if len(xs) == 0:
        raise ValueError("silueta vacía (¿el fondo no es magenta?)")
    x0, x1, y0, y1 = xs.min(), xs.max() + 1, ys.min(), ys.max() + 1
    og = cv2.cvtColor(orig[..., :3].astype(np.uint8), cv2.COLOR_RGB2GRAY).astype(np.float32)
    gg = cv2.cvtColor(gpt[..., :3].astype(np.uint8), cv2.COLOR_RGB2GRAY).astype(np.float32)
    # trabajo a ~320 px de ancho del original
    k = 320.0 / W
    o_s = cv2.resize(og, (int(W * k), int(H * k)), interpolation=cv2.INTER_AREA)
    o_feat = np.dstack([o_s, edges(o_s) * 2])
    tpl_g = gg[y0:y1, x0:x1]
    tpl_m = mask[y0:y1, x0:x1].astype(np.float32)
    base = W / float(gpt.shape[1])
    base2 = H / float(gpt.shape[0])
    best = None
    for s in np.unique(np.concatenate([np.linspace(min(base, base2) * .7, max(base, base2) * 1.3, 48)])):
        tw, th = int((x1 - x0) * s * k), int((y1 - y0) * s * k)
        if tw < 8 or th < 8 or tw > o_s.shape[1] or th > o_s.shape[0]:
            continue
        t = cv2.resize(tpl_g, (tw, th), interpolation=cv2.INTER_AREA)
        tm = (cv2.resize(tpl_m, (tw, th), interpolation=cv2.INTER_AREA) > .5).astype(np.float32)
        if tm.sum() < 20:
            continue
        t_feat = np.dstack([t, edges(t) * 2])
        r = cv2.matchTemplate(o_feat, t_feat, cv2.TM_CCORR_NORMED, mask=np.dstack([tm, tm]))
        r = np.nan_to_num(r, nan=-1, posinf=-1, neginf=-1)
        _, mv, _, ml = cv2.minMaxLoc(r)
        if best is None or mv > best[0]:
            best = (mv, s, ml)
    if best is None:
        raise ValueError("no encaja ninguna escala")
    mv, s, (lx, ly) = best
    # refinado fino a resolución completa alrededor de la mejor posición
    dx, dy = lx / k - x0 * s, ly / k - y0 * s
    best2 = (-2, s, dx, dy)
    of = np.dstack([og, edges(og) * 2])
    for s2 in np.linspace(s * .97, s * 1.03, 7):
        tw, th = int(round((x1 - x0) * s2)), int(round((y1 - y0) * s2))
        t = cv2.resize(tpl_g, (tw, th), interpolation=cv2.INTER_AREA)
        tm = (cv2.resize(tpl_m, (tw, th), interpolation=cv2.INTER_AREA) > .5).astype(np.float32)
        cx, cy = int(round(x0 * s2 + dx)), int(round(y0 * s2 + dy))
        R = 12
        ax0, ay0 = max(0, cx - R), max(0, cy - R)
        ax1, ay1 = min(W, cx + tw + R), min(H, cy + th + R)
        if ax1 - ax0 < tw or ay1 - ay0 < th:
            continue
        r = cv2.matchTemplate(of[ay0:ay1, ax0:ax1], np.dstack([t, edges(t) * 2]), cv2.TM_CCORR_NORMED, mask=np.dstack([tm, tm]))
        r = np.nan_to_num(r, nan=-1, posinf=-1, neginf=-1)
        _, mv2, _, ml2 = cv2.minMaxLoc(r)
        if mv2 > best2[0]:
            best2 = (mv2, s2, ax0 + ml2[0] - x0 * s2, ay0 + ml2[1] - y0 * s2)
    return best2[1], best2[2], best2[3], best2[0]


def build(orig_path, gpt_path, out_path):
    orig = load_rgba(orig_path)
    gpt = load_rgba(gpt_path)
    mask = silhouette(gpt)
    s, dx, dy, score = align(orig, gpt, mask)
    H, W = orig.shape[:2]
    M = np.float32([[s, 0, dx], [0, s, dy]])
    wm = cv2.warpAffine(mask.astype(np.float32), M, (W, H), flags=cv2.INTER_LINEAR) > .5
    out = orig.copy()
    out[..., 3] = np.where(wm, orig[..., 3], 0)
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    Image.fromarray(out.astype(np.uint8), "RGBA").save(out_path)
    return score, wm.mean()


def art_of(game_dir):
    """id -> id de la ilustración que usa (cartas con artOf, resuelto en cadena)."""
    m = {}
    try:
        src = open(os.path.join(game_dir, "data", "cards.lua"), encoding="utf-8").read()
        for line in src.splitlines():
            i = re.search(r'id="([^"]+)"', line)
            a = re.search(r'artOf="([^"]+)"', line)
            if i and a:
                m[i.group(1)] = a.group(1)
    except OSError:
        pass
    return m


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    here = os.path.dirname(os.path.abspath(__file__))
    ap.add_argument("--art", default=os.path.join(here, "..", "game", "art"))
    ap.add_argument("--out", default=os.path.join(here, "..", "game", "art", "pop"))
    a = ap.parse_args()
    src = a.src
    if src.endswith(".zip"):
        tmp = tempfile.mkdtemp()
        with zipfile.ZipFile(src) as z:
            for n in z.namelist():
                if n.lower().endswith(".png") and not n.startswith("__MACOSX"):
                    with open(os.path.join(tmp, os.path.basename(n)), "wb") as f:
                        f.write(z.read(n))
        src = tmp
    files = [f for f in sorted(os.listdir(src)) if f.lower().endswith(".png")]
    bad = 0
    for f in files:
        name = re.sub(r"_pop$", "", os.path.splitext(f)[0].lower())
        full = name.endswith("_fullart")
        cid = name[:-len("_fullart")] if full else name
        src_id = cid
        aof = art_of(os.path.dirname(os.path.abspath(a.art)))
        seen = 0
        while not os.path.exists(os.path.join(a.art, "fullart" if full else "ilustraciones", src_id + ".png")) and src_id in aof and seen < 8:
            src_id = aof[src_id]; seen += 1
        orig = os.path.join(a.art, "fullart" if full else "ilustraciones", src_id + ".png")
        if not os.path.exists(orig):
            print("%-22s sin original (%s)" % (f, orig)); bad += 1; continue
        out = os.path.join(a.out, cid + ("_fullart" if full else "") + "_pop.png")
        try:
            score, cover = build(orig, os.path.join(src, f), out)
            flag = "" if score > .8 and .02 < cover < .85 else "   <-- REVISAR"
            print("%-22s encaje %.3f  ocupa %4.1f%%  -> %s%s" % (f, score, cover * 100, os.path.relpath(out), flag))
        except Exception as e:
            print("%-22s ERROR %s" % (f, e)); bad += 1
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
