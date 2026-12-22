#!/usr/bin/env bash
# autopilot do brief ao relatorio: Godot de verdade, claude e higgsfield falsos.
source "$(dirname "$0")/lib.sh"; need_godot
export MOCK="$TMP/m"; mkdir -p "$MOCK"
P="$TMP/p"; project "$P"; mkdir -p "$P/.spec/init"; cp "$GOLDEN/game-brief.md" "$P/.spec/init/"; glbs "$P"
pilot() { (cd "$P" && bash scripts/autopilot.sh "$@") > "$MOCK/out" 2>&1; }

echo "== do brief ao relatorio, sem perguntas (e com o higgsfield caindo no meio)"
mkdir -p "$FAKE_HF_DIR"; echo 1 > "$FAKE_HF_DIR/down"; export AUTOPILOT_ART_WAITS="1 1 1 1"
pilot; eq 0 $? "termina"
[ "$FAIL" = 0 ] || tail -n 40 "$MOCK/out"
eq "concept stories feel art tech phases assets build polish-1 polish-2 ship" "$(tr '\n' ' ' < "$P/.autopilot/done" | sed 's/ $//')" "todas as etapas, na ordem"
has "$MOCK/out" "stories: ainda com 1 problema(s)" "documento com defeito volta para conserto"
eq 7 "$(awk -F'\t' '$2 == "approved"' "$P/ArtSource/status.tsv" | wc -l)" "arte gerada e aprovada sem humano"
has "$P/.spec/polish/polish-1/REVIEW.md" "iterate" "critico pediu uma rodada"
has "$P/.autopilot/polish-1/feel.txt" "feel: VERDE" "critico recebe medidas"
if ls "$P/.autopilot/polish-1/shots/"*.png "$P/.autopilot/polish-1/soak/"*.png > /dev/null 2>&1; then ok "critico recebe imagens"; else bad "critico recebe imagens"; fi
has "$P/RELATORIO.md" "| feel | verde |" "relatorio com os gates"
eq "" "$(cd "$P" && git status --porcelain)" "tudo commitado"
calls=$(cat "$MOCK/calls")
pilot; eq 0 $? "rodar de novo nao refaz nada"; eq "$calls" "$(cat "$MOCK/calls")" "nenhuma sessao nova"

echo "== notas do jogador viram uma rodada"
pilot tune "o pulo esta flutuante"; eq 0 $? "tune termina"
grep -l "o pulo esta flutuante" "$MOCK"/prompt-*.txt > /dev/null && ok "critico recebe as notas" || bad "critico recebe as notas"
has "$P/.autopilot/done" "tune-1" "rodada registrada"
summary
