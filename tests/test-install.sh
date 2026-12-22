#!/usr/bin/env bash
# instalador: projeto novo, atualizacao e projeto que ja existia.
source "$(dirname "$0")/lib.sh"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
inst() { bash "$REPO/scripts/install.sh" "$@" > "$TMP/out" 2>&1; }

echo "== projeto novo"
mkdir "$TMP/a b"; inst "$TMP/a b"; eq 1 $? "sem project.godot e sem --new recusa"
inst --dry-run --new "Meu \"Jogo\" & Cia" "$TMP/a b"; eq "" "$(ls -A "$TMP/a b")" "dry-run nao escreve"
inst --new "Meu \"Jogo\" & Cia" "$TMP/a b"; eq 0 $? "cria"
has "$TMP/a b/project.godot" 'config/name="Meu Jogo & Cia"' "nome do jogo"
eq "" "$(cd "$TMP/a b" && git status --porcelain)" "nasce commitado"
[ -x "$TMP/a b/scripts/autopilot.sh" ] && ok "scripts executaveis" || bad "scripts executaveis"
eq "$REPO" "$(cat "$TMP/a b/.autopilot/plugin-root")" "autopilot sabe onde esta o plugin"
inst "$TMP/a b"; eq 0 $? "reinstalar"; eq 0 "$(grep -cvE '^igual' "$TMP/out")" "nao muda nada"
mkdir "$TMP/x"; touch "$TMP/x/package.json"; inst --new X "$TMP/x"; eq 1 $? "nao vira jogo a pasta de outro projeto"

echo "== projeto que ja existia"
P="$TMP/p"; mkdir -p "$P/scripts"; echo 'config_version=5' > "$P/project.godot"
echo "# meu" > "$P/CLAUDE.md"; echo "meu.txt" > "$P/.gitignore"; echo "alterado" > "$P/scripts/gd.sh"
inst "$P"; eq 2 $? "avisa arquivo diferente"; has "$P/scripts/gd.sh" "alterado" "e nao sobrescreve"
has "$P/CLAUDE.md" "# meu" "CLAUDE.md preservado"; has "$P/.gitignore" "meu.txt" ".gitignore preservado"; has "$P/.gitignore" "/.phases/" "e completado"
eq 'config_version=5' "$(cat "$P/project.godot")" "project.godot intocado"
inst --force "$P"; eq 0 $? "--force atualiza"; inst "$P"; eq 1 "$(grep -c 'bc-harness-games:start' "$P/CLAUDE.md")" "um bloco so no CLAUDE.md"

echo "== coerencia do plugin"
eq "" "$(grep -rliE 'unity|ralph\.ps1' "$REPO" --include='*.md' --include='*.sh' --include='*.py' --include='*.gd' --include='*.json' --exclude-dir=.git --exclude=test-install.sh)" "sem sobra de Unity"
for s in $(grep -rhoE 'bc-harness-games:[a-z-]+' "$REPO/skills" "$REPO/template" "$REPO/README.md" | cut -d: -f2 | grep '^game' | sort -u); do
  [ -f "$REPO/skills/$s/SKILL.md" ] || bad "skill citada que nao existe: $s"
done
for f in $(grep -rhoE '(docs/[A-Z-]+\.md|scripts/[a-z_/]+\.(sh|py))' "$REPO/skills" "$REPO/template/docs" "$REPO/template/CLAUDE.fragment.md" | sort -u); do
  [ -f "$REPO/template/$f" ] || [ -f "$REPO/$f" ] || bad "arquivo citado que nao existe: $f"
done
probes=$(grep -oE '^\| `[a-z_`, ]+` \|' "$REPO/template/docs/FEEL-PROBES.md" | grep -oE '[a-z]+_?[a-z_]*' | sort -u)
for m in $(python3 -c "import sys; sys.path.insert(0, '$REPO/template/scripts'); import spec_check; print(*spec_check.METRICS)"); do
  grep -qx "$m" <<< "$probes" || bad "medida sem documentacao: $m"
  grep -q "\"$m\"" "$REPO/template/addons/harness/feel_probe.gd" || bad "medida que o Godot nao sabe medir: $m"
done
ok "referencias conferidas"
summary
