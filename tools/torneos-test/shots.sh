#!/bin/sh
# Genera las imágenes de la escena de torneos (réplica con love_stub.lua + Chrome sin cabeza). Uso: sh tools/torneos-test/shots.sh [escenario ...]
cd "$(dirname "$0")/../.." || exit 1
list="${*:-hub hub_mine create create_pot room room_host se_mid de_mid league swiss groups groups_ko rounds champion big32}"
for s in $list; do
  n=$(echo "$s" | tr ':' '_')
  texlua tools/torneos-test/shot_scene.lua "$s" "/tmp/o2-torneos-$n.html" >/dev/null || { echo "FALLA $s"; continue; }
  python3 tools/torneos-test/render.py "/tmp/o2-torneos-$n.html" "/tmp/o2-torneos-$n.png" >/dev/null
  echo "/tmp/o2-torneos-$n.png"
done
