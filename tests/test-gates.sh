#!/usr/bin/env bash
# gd.sh com Godot de verdade: os gates aprovam o fixture bom, reprovam o ruim e nao ficam presos.
source "$(dirname "$0")/lib.sh"; need_godot
P="$TMP/p"; project "$P"; cd "$P" || exit 1
gd() { bash scripts/gd.sh "$@" > "$TMP/out" 2>&1; }

echo "== testes"
gd test; eq 0 $? "suite verde"
s=$SECONDS; gd test; has "$TMP/out" "cache" "arvore igual nao roda de novo"
printf 'extends GameTest\n\nfunc test_red() -> void:\n\tcheck(false, "motivo")\n\nfunc test_error() -> void:\n\tvar n: Node = null\n\tn.get_name()\n' > tests/unit/test_red.gd
gd test tests/unit/test_red.gd; eq 1 $? "teste vermelho reprova"
has "$TMP/out" "motivo" "diz o motivo"; has "$TMP/out" "test_error" "erro de script reprova"
rm -f tests/unit/test_red.gd*

echo "== feel: o bom passa, o ruim reprova pelo motivo certo"
gd feel --spec "$REPO/tests/probes.md"; eq 1 $? "conjunto com probes ruins fica vermelho"
for i in 1 3 4; do has "$TMP/out" "OK     FP-$i" "FP-$i verde"; done
eq "16.667" "$(awk -F'\t' '$1 ~ /response_ms/ { print $2; exit }' .phases/feel/FP-1.tsv)" "reacao no mesmo tick mede um quadro"
for i in 2 5 6; do has "$TMP/out" "FALHOU FP-$i" "FP-$i vermelha"; done
grep -qE 'FAIL +time_to_speed' "$TMP/out" && ok "aceleracao mole detectada" || bad "aceleracao mole detectada"
grep -qE 'FAIL +foot_slide' "$TMP/out" && ok "pe patinando detectado" || bad "pe patinando detectado"
grep -qE 'FAIL +camera_occluded' "$TMP/out" && ok "parede na frente da camera detectada" || bad "parede na frente da camera detectada"
grep -qE 'FAIL.*pose_frozen_moving' "$TMP/out" && ok "estatua deslizante detectada" || bad "estatua deslizante detectada"

echo "== screenshots e soak"
gd shot res://scenes/good_2d.tscn main 1; eq 0 $? "cena boa"
gd shot res://scenes/empty.tscn; eq 1 $? "cena vazia reprova"
dark() { # nome, cor do retangulo pequeno
  printf '[gd_scene format=3]\n\n[node name="Dark" type="Node2D"]\n\n[node name="Bg" type="ColorRect" parent="."]\noffset_right = 4000.0\noffset_bottom = 4000.0\ncolor = Color(0, 0, 0, 1)\n\n[node name="Lamp" type="ColorRect" parent="."]\noffset_left = 200.0\noffset_top = 150.0\noffset_right = 320.0\noffset_bottom = 240.0\ncolor = %s\n' "$2" > "scenes/$1.tscn"
}
dark lantern "Color(1, 0.8, 0.4, 1)"; gd shot res://scenes/lantern.tscn; eq 0 $? "jogo escuro com uma luz passa"
dark black "Color(0.01, 0.01, 0.01, 1)"; gd shot res://scenes/black.tscn; eq 1 $? "tela preta reprova"
rm -f scenes/lantern.tscn scenes/black.tscn
gd soak --seeds 2 --seconds 20 --no-frames; eq 0 $? "soak verde"

echo "== Godot travado nao prende o gate"
cat > "$TMP/hang" << H
#!/usr/bin/env bash
case "\$*" in *--display-driver*feel_probe*) [ -f "$TMP/hung" ] || { touch "$TMP/hung"; exec sleep 500; } ;; esac
exec "$GODOT_BIN" "\$@"
H
chmod +x "$TMP/hang"; s=$SECONDS
GODOT="$TMP/hang" gd feel --spec "$REPO/tests/probes.md" FP-1; eq 0 $? "repete e mede"
[ -f "$TMP/hung" ] || echo "        (sem tela aqui: o travamento nao foi exercitado)"
[ $((SECONDS - s)) -lt 30 ] && ok "em $((SECONDS - s)) s, nao em 300" || bad "levou $((SECONDS - s)) s"
summary
