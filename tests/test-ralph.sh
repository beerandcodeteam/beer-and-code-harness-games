#!/usr/bin/env bash
# ralph de ponta a ponta: Godot de verdade, claude falso.
source "$(dirname "$0")/lib.sh"; need_godot
ralph() { (cd "$1" && shift && bash scripts/ralph.sh "$@") > "$MOCK/out" 2>&1; }
settle() { (cd "$1" && python3 scripts/art/hfart.py settle > /dev/null && git add -A && git commit -q -m art); }

echo "== caminho feliz: gates, imagens ao verificador, um commit por fase"
export MOCK="$TMP/m1"; mkdir -p "$MOCK"; project "$TMP/p1" spec; settle "$TMP/p1"
ralph "$TMP/p1"; eq 0 $? "termina verde"
has "$MOCK/out" "Gate 2 — feel: FP-1 FP-2 FP-3 FP-4" "mede as probes da fase"
has "$MOCK/out" "Gate 2 — marco: fluxos e2e e soak" "marco roda e2e e soak"
has "$MOCK/out" "Fase critica: ate 6 ciclos" "fase critica ganha ciclos"
has "$MOCK/impl-1.txt" "## Olhe o que voce fez" "agente recebe as regras do Godot"
has "$MOCK/impl-2.txt" "ART-4 (procedural)" "agente sabe o que desenhar em codigo"
verify=$(grep -l '^RALPH_VERIFY' "$MOCK"/prompt-*.txt | tail -n 1)
has "$verify" "expect: the hero in the middle" "verificador recebe o expect"
if [ -f "$TMP/p1/.phases/logs/phase-02.visual-1/p2-level.png" ]; then ok "screenshot tirado"; else bad "screenshot tirado"; fi
has "$verify" "FP-1.zoom.png" "verificador recebe as tiras de movimento"
eq "feat(phase-2): Level" "$(cd "$TMP/p1" && git log --format=%s -1)" "um commit por fase"
eq "" "$(cd "$TMP/p1" && git status --porcelain)" "arvore limpa no fim"

echo "== varios gates vermelhos: todas as causas na mesma correcao"
export MOCK="$TMP/m2"; mkdir -p "$MOCK"; project "$TMP/p2" spec; settle "$TMP/p2"
cat > "$MOCK/hook-impl-1.sh" << 'H'
cp scripts/player_2d.gd "$MOCK/good.gd"
sed -i 's/2400.0 if good/200.0 if good/' scripts/player_2d.gd
printf 'extends GameTest\n\nfunc test_red() -> void:\n\tcheck_eq(1, 2, "conta errada")\n' > tests/unit/test_red.gd
H
printf 'cp "$MOCK/good.gd" scripts/player_2d.gd; rm -f tests/unit/test_red.gd*\n' > "$MOCK/hook-impl-2.sh"
ralph "$TMP/p2" --to 1; eq 0 $? "recupera no ciclo 2"
has "$MOCK/out" "Gate 2 vermelho — testes feel" "reprova testes e feel juntos"
has "$MOCK/impl-2.txt" "conta errada" "correcao recebe o teste vermelho"
has "$MOCK/impl-2.txt" "time_to_speed" "correcao recebe a medida de feel"
eq 2 "$(cat "$MOCK/impl")" "uma correcao bastou"

echo "== arte pendente segura a fase; limite de uso espera sem gastar ciclo"
export MOCK="$TMP/m3"; mkdir -p "$MOCK"; project "$TMP/p3" spec; touch "$MOCK/limit-once"
RALPH_LIMIT_WAIT_DEFAULT=1 ralph "$TMP/p3"; eq 3 $? "para com exit 3"
has "$MOCK/out" "aguardando 1s ate retomar" "esperou o limite"
has "$MOCK/out" "ART-4 (pending)" "diz o que falta"
hasnt "$MOCK/out" "Ciclo de correcao" "limite nao consome ciclo"
summary
