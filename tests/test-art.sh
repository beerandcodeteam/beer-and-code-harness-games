#!/usr/bin/env bash
# hfart.py e a montagem de animacoes no Godot, com higgsfield falso.
source "$(dirname "$0")/lib.sh"; need_godot
P="$TMP/p"; project "$P" spec; glbs "$P"; cd "$P" || exit 1
hf() { python3 scripts/art/hfart.py "$@" > "$TMP/out" 2>&1; }
approve_all() { for a in $(awk -F'\t' '$2 ~ /review$/ { print $1 }' ArtSource/status.tsv); do python3 scripts/art/hfart.py approve "$a" > /dev/null; done; }
fresh() { rm -rf ArtSource assets; export FAKE_HF_DIR="$TMP/hf-$RANDOM"; mkdir -p "$FAKE_HF_DIR"; }

echo "== do pedido ao personagem animado"
hf batch; has "$TMP/out" "dry run" "sem --yes so cota"
hf batch --yes; hf reviewing; eq 1 "$(grep -c '^ART-' "$TMP/out")" "a prova de estilo vai sozinha na frente"
for i in 1 2; do approve_all; hf batch --yes; done; hf reviewing; has "$TMP/out" "ArtSource/ART-3/clips.png" "revisor recebe folha de quadros"
approve_all; hf check ART-2 ART-3 ART-7; eq 0 $? "tudo aprovado"
map=$(python3 -c 'import json;print(*[c["anim"] for m in json.load(open("ArtSource/build.json"))["models"] for c in m["clips"].values()])')
eq "Idle Casual_Walk Regular_Jump" "$map" "cada clip toca a animacao certa"
hf remap ART-2 idle=Regular_Jump jump=Idle; eq 0 $? "clip trocado se corrige sem gastar"

echo "== textura"
cat > "$TMP/tile.py" << 'PY'
import sys
import numpy as np
from PIL import Image
if sys.argv[1] == "make":  # listras sob luz desigual: as bordas nao casam
    y, x = np.mgrid[0:256, 0:256]
    a = (0.3 + 0.4 * ((x // 9 + y // 13) % 2)) * (0.6 + 0.8 * x / 256)
    Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8)).convert("RGB").save(sys.argv[2])
else:  # o salto na emenda nao passa do maior salto que ja existe dentro da imagem
    a = np.asarray(Image.open(sys.argv[2]).convert("RGB")).astype(float)
    inside = [np.abs(np.diff(a, axis=i)).mean(axis=(1 - i, 2)).max() for i in (0, 1)]
    edge = [np.abs(a[0] - a[-1]).mean(), np.abs(a[:, 0] - a[:, -1]).mean()]
    sys.exit(any(e > 1.05 * i for e, i in zip(edge, inside)))
PY
python3 "$TMP/tile.py" make "$TMP/raw.png"
python3 scripts/art/vendor/pipeline.py "$TMP/raw.png" -o "$TMP/tile"; eq 0 $? "gera"
for m in basecolor normal roughness height; do python3 "$TMP/tile.py" check "$TMP/tile_$m.png"; eq 0 $? "$m emenda nos quatro lados"; done

echo "== dinheiro"
fresh; export FAKE_HF_PRICE=40; hf batch --yes; approve_all; hf batch --yes; hf batch --yes; eq 4 $? "para no teto"
hf budget; has "$TMP/out" "spent: 80" "nunca passa do teto"
hf settle; hf check ART-5; has "$TMP/out" "(procedural)" "o que faltou vira arte em codigo"
fresh; export FAKE_HF_PRICE=5; echo 1 > "$FAKE_HF_DIR/down"; hf batch --yes; eq 6 $? "servico fora do ar tem codigo proprio"
hf budget; has "$TMP/out" "spent: 0" "pedido recusado nao conta como gasto"
hf batch --yes; eq 0 $? "e a arte continua quando ele volta"
fresh; export FAKE_HF_FAIL=gpt_image_2; for i in 1 2 3; do hf batch --yes; done; hf batch --yes; hf list
grep -q '^ART-1 .*pending' "$TMP/out" && ok "tres falhas e desiste do asset" || bad "tres falhas e desiste do asset"
summary
