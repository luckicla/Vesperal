#!/usr/bin/env python3
"""Convierte los .html que genera love_stub.lua en PNG con Chrome sin cabeza.
Uso: python3 tools/torneos-test/render.py entrada.html salida.png [entrada2.html salida2.png ...]"""
import subprocess, sys, os

def render(src, dst):
    cmd = ["google-chrome", "--headless=new", "--no-sandbox", "--disable-gpu", "--hide-scrollbars", "--allow-file-access-from-files",
           "--force-device-scale-factor=1", "--window-size=1280,720", "--virtual-time-budget=2000", "--screenshot=" + dst,
           "file://" + os.path.abspath(src)]
    subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=60)

args = sys.argv[1:]
for i in range(0, len(args), 2):
    render(args[i], args[i + 1])
    print(args[i + 1])
