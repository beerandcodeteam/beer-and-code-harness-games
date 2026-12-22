# Base dos testes: projeto-fixture com o tooling do template, claude e higgsfield falsos, Godot de verdade.
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); echo "  ok    $1"; }
bad() { FAIL=$((FAIL + 1)); echo "  FALHA $1"; }
eq()  { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3 (esperado '$1', veio '$2')"; fi; }
has() { if grep -qF -- "$2" "$1" 2> /dev/null; then ok "$3"; else bad "$3 (falta '$2' em $1)"; fi; }
hasnt() { if grep -qF -- "$2" "$1" 2> /dev/null; then bad "$3 ('$2' em $1)"; else ok "$3"; fi; }
summary() { echo; echo "verdes: $PASS · vermelhos: $FAIL"; [ "$FAIL" -eq 0 ]; }

GAMES="${BC_GAMES_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/bc-harness-games}"
export GOLDEN="$REPO/tests/spec" BC_GAMES_PLUGIN="$REPO" HIGGSFIELD_BIN="$REPO/tests/fake-higgsfield.py"
mkdir -p "$TMP/bin"; ln -s "$REPO/tests/fake-claude" "$TMP/bin/claude"
[ -x "$GAMES/venv/bin/python" ] && printf '#!/bin/sh\nexec "%s" "$@"\n' "$GAMES/venv/bin/python" > "$TMP/bin/python3" && chmod +x "$TMP/bin/python3"
export PATH="$TMP/bin:$PATH"

need_godot() {
  mkdir -p "$TMP/probe/scripts"; cp "$REPO/template/scripts/gd.sh" "$REPO/template/scripts/godot.version" "$TMP/probe/scripts/"
  touch "$TMP/probe/project.godot"
  GODOT_BIN=$(bash "$TMP/probe/scripts/gd.sh" doctor 2> /dev/null | awk '$1 == "OK" && $2 == "godot" { print $3 }')
  [ -n "$GODOT_BIN" ] || { echo "sem Godot: rode antes 'bash template/scripts/gd.sh setup --python'"; exit 1; }
}

project() { # dir [spec]
  mkdir -p "$1"
  cp -r "$REPO/tests/fixture/." "$1/"
  cp -r "$REPO/template/addons" "$REPO/template/scripts" "$1/"
  cp "$REPO/template/gitignore" "$1/.gitignore"
  if [ "${2:-}" = spec ]; then
    mkdir -p "$1/.spec/init"; cp "$GOLDEN"/*.md "$1/.spec/init/"
    (cd "$1" && for d in concept stories feel art tech phases; do python3 scripts/spec_check.py stamp "$d"; done)
  fi
  (cd "$1" && git init -q -b main && git config user.email t@example.invalid && git config user.name t \
    && bash scripts/gd.sh import > /dev/null 2>&1; git add -A && git commit -q -m fixture)
}

glbs() { # os GLB que o higgsfield falso devolve
  export FIXTURE_GLB="$TMP/rig.glb" FIXTURE_CLIPS_GLB="$TMP/clips.glb" FAKE_HF_DIR="$TMP/hf"
  "$GODOT_BIN" --headless --path "$1" -s res://tools/make_glb.gd -- "$FIXTURE_GLB" > /dev/null 2>&1
  "$GODOT_BIN" --headless --path "$1" -s res://tools/make_glb.gd -- "$FIXTURE_CLIPS_GLB" Idle Casual_Walk Regular_Jump > /dev/null 2>&1
}
