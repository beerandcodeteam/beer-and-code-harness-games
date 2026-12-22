#!/usr/bin/env bash
# spec_check: aceita a spec boa, em formas validas diferentes, e acusa cada defeito plantado. Sem Godot.
source "$(dirname "$0")/lib.sh"
P="$TMP/p"; mkdir -p "$P"; cp -r "$REPO/tests/fixture/." "$P/"; cp -r "$REPO/template/scripts" "$P/"; cd "$P" || exit 1
I=.spec/init
fresh() { rm -rf .spec; mkdir -p $I; cp "$GOLDEN"/*.md $I/; }
run() { # doc: carimba e confere
  for d in concept stories feel art tech phases; do python3 scripts/spec_check.py stamp "$d"; done
  python3 scripts/spec_check.py check "$1" > out 2>&1
}
good() { run "$1"; eq "" "$(cat out)" "$2"; }
# nome, documento, trecho esperado na queixa, expressao sed, [arquivo alterado: default o do documento]
plant() {
  fresh; local f; f=$(python3 scripts/spec_check.py status | awk -v d="$2" '$1 == d { print $2 }')
  cp "$I/$f" before; sed -i -E "$4" "$I/$f"
  if cmp -s before "$I/$f"; then bad "$1 (o sed nao mudou nada)"; return; fi
  run "$2"; has out "$3" "$1"
}

echo "== a spec boa passa"
fresh; for d in brief concept stories feel art tech phases; do good "$d" "$d"; done
sed -i -E 's/Covers:\*\* mechanic 1/Covers:** mecânicas 1 e 2/' $I/player-stories.md; good stories "Covers com lista em portugues"
fresh; sed -i 's/^## Juice$/### Extra\n\n| Layer | What |\n|---|---|\n| lean | tilt |\n\n## Juice/' $I/game-feel.md; good feel "segunda tabela na secao"
fresh; sed -i 's/^move_left, move_right, jump\.$/```\n# teclado\nmove_left move_right jump\n```/' $I/technical-design.md; good tech "comentario dentro de bloco de codigo"
fresh; sed -i 's/^Small\.$/Small: `test_<nome da classe>.gd`./' $I/technical-design.md; good tech "codigo entre crases nao e sobra de template"
fresh; sed -i 's/speeds live in DATA-1/speeds live in DATA-1; never ask the developer/' $I/game-phases.md; good phases "'never ask the developer' nao e espera"

echo "== cada defeito e acusado"
plant "milestone inventado" stories "Milestone must be" 's/^(\| PS-1.2 .*)Prototype/\1Soon/'
plant "mecanica sem story" stories "mechanic 1 of the concept" 's/Covers:\*\* mechanic 1/Covers:** none/'
plant "probe repetida" feel "FP-1 appears twice" 's/^### FP-2:/### FP-1:/'
plant "estado inexistente" feel "state 'fly' is not" 's/^    "run"$/    "fly"/'
plant "tempo depois do fim" feel "after the end" 's/"to": 1\.9,/"to": 9,/'
plant "when invalido" feel "when must be" 's/"when": "all"/"when": "sometimes"/'
plant "chave errada" feel "unknown check key 'maximum'" 's/"max": 0\.15/"maximum": 0.15/'
plant "limite impossivel" feel "under two frames" 's/"max": 50/"max": 10/'
plant "min acima do max" feel "min above max" 's/"max": 0\.65/"max": 0.1/'
plant "clip que ninguem toca" art "never play" 's/hurt=custom/burp=custom/; s/hurt: recoils/burp: recoils/'
plant "mesmo destino" art "same Target" 's#assets/characters/hero2d.tres#assets/characters/hero.tscn#; s#Kind:\*\* character2d#Kind:** character#; s/idle=idle:loop:8f run=run:loop:12f:14fps hurt=custom:once:6f/idle=0:loop/; /Clip prompts/d'
plant "risco visual sem saida" art "visual risk without" 's/ \*\*Retire by:\*\* look-dev\.//'
plant "sem camadas de colisao" tech "## Collision Layers" '/^## Collision Layers/d'
plant "cena de probe fora da tecnica" tech "is not described" 's/^good_2d\.tscn\.$/main.tscn./'
plant "ref que nao existe" phases "no asset produces it" 's#ref: ArtSource/ART-3/concept.png#ref: assets/nada.png#'
plant "sem fase critica no comeco" phases "none of the first 3" '/^\*\*Critical/d'
plant "espera humano" phases "waits for a human" 's/the crate is in the scene/ask the developer/'
plant "story so no Overview" phases "PS-1.2 is in no phase" 's/PS-1\.1, PS-1\.2/PS-1.1/; s/^Two phases\.$/Two phases, PS-1.2./'
fresh; mv scenes/good_2d.tscn hidden.tscn; run phases; has out "no task up to here builds" "probe antes da cena existir"; mv hidden.tscn scenes/good_2d.tscn
summary
