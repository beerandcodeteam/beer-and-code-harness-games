#!/usr/bin/env bash
#
# install.sh — instala (ou atualiza) o bc-harness-games num projeto Godot.
#
#   bash install.sh [--dry-run] [--force] [--new "Nome do Jogo"] [dir-do-projeto]
#
#   --new       cria o projeto Godot na pasta (project.godot, exports, git, 1o commit)
#   --dry-run   so mostra o que faria
#   --force     sobrescreve arquivos do harness que o projeto tem diferentes
#
# Sem --force, arquivo diferente e mantido e listado como DIFERENTE.
# .gitattributes, .gitignore e CLAUDE.md nunca sao sobrescritos: recebem so o
# que falta (o CLAUDE.md, um bloco delimitado que e atualizado a cada run).
#
# Exit: 0 instalado; 1 uso errado ou nao e projeto Godot; 2 sobraram DIFERENTES.

set -euo pipefail

PLUGIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEMPLATE="$PLUGIN/template"
DRY=false; FORCE=false; NEW=""; PROJECT=""
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY=true ;;
    --force) FORCE=true ;;
    --new) NEW="${2:-}"; [ -n "$NEW" ] || { echo "install: --new precisa do nome do jogo" >&2; exit 1; }; shift ;;
    -h|--help) sed -n '3,17p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "install: opcao desconhecida: $1" >&2; exit 1 ;;
    *) [ -z "$PROJECT" ] || { echo "install: mais de um diretorio informado" >&2; exit 1; }; PROJECT="$1" ;;
  esac
  shift
done
PROJECT="${PROJECT:-.}"
[ -d "$PROJECT" ] || { echo "install: '$PROJECT' nao existe" >&2; exit 1; }

CREATE=false
if [ ! -f "$PROJECT/project.godot" ]; then
  if [ -z "$NEW" ]; then
    echo "install: '$PROJECT' nao tem project.godot. Para criar um jogo aqui: --new \"Nome\"" >&2; exit 1
  fi
  if [ -n "$(find "$PROJECT" -mindepth 1 -maxdepth 1 ! -name .git ! -name .claude ! -name .spec ! -name docs ! -name 'README*' ! -name CLAUDE.md -print -quit)" ]; then
    echo "install: '$PROJECT' ja tem outros arquivos; crie o jogo numa pasta vazia" >&2; exit 1
  fi
  CREATE=true
fi

DIFFERENT=0
say() { printf '%-11s %s\n' "$1" "$2"; }

put() { # origem destino-relativo
  local src="$1" rel="$2" dst="$PROJECT/$2"
  if [ ! -e "$dst" ]; then say "novo" "$rel"
  elif cmp -s "$src" "$dst"; then say "igual" "$rel"; return 0
  elif $FORCE; then say "sobrescrito" "$rel"
  else say "DIFERENTE" "$rel"; DIFFERENT=$((DIFFERENT + 1)); return 0
  fi
  $DRY && return 0
  mkdir -p "$(dirname "$dst")"
  cp "$src" "$dst"
}

# Acrescenta ao arquivo as linhas do template que ele ainda nao tem.
merge_lines() { # origem destino-relativo
  local src="$1" rel="$2" dst="$PROJECT/$2" line missing=()
  if [ ! -e "$dst" ]; then put "$src" "$rel"; return 0; fi
  while IFS= read -r line; do
    case "$line" in ''|'#'*) continue ;; esac
    tr -d '\r' < "$dst" | grep -qxF -- "$line" || missing+=("$line")
  done < "$src"
  if [ "${#missing[@]}" -eq 0 ]; then say "igual" "$rel"; return 0; fi
  say "completado" "$rel (${#missing[@]} linhas)"
  $DRY && return 0
  { echo; echo "# bc-harness-games"; printf '%s\n' "${missing[@]}"; } >> "$dst"
}

# Troca so o bloco entre as marcas; o resto do CLAUDE.md e do projeto.
put_block() {
  local src="$TEMPLATE/CLAUDE.fragment.md" dst="$PROJECT/CLAUDE.md" tmp
  tmp="$(mktemp)"
  if [ -f "$dst" ]; then
    awk '/<!-- bc-harness-games:start -->/ { skip = 1 } !skip { print } /<!-- bc-harness-games:end -->/ { skip = 0 }' "$dst" \
      | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}' > "$tmp"
    [ -s "$tmp" ] && echo >> "$tmp"
  fi
  cat "$src" >> "$tmp"
  if [ -f "$dst" ] && cmp -s "$tmp" "$dst"; then say "igual" "CLAUDE.md"
  else
    say "bloco" "CLAUDE.md"
    $DRY || cp "$tmp" "$dst"
  fi
  rm -f "$tmp"
}

if $CREATE; then
  say "novo" "project.godot ($NEW)"
  if ! $DRY; then
    name="${NEW//\\/}"; name="${name//\"/}"
    awk -v n="$name" '{ i = index($0, "GAME_NAME"); if (i) $0 = substr($0, 1, i - 1) n substr($0, i + 9); print }' \
      "$TEMPLATE/project.godot" > "$PROJECT/project.godot"
  fi
fi
[ -f "$PROJECT/export_presets.cfg" ] || put "$TEMPLATE/export_presets.cfg" export_presets.cfg

while IFS= read -r f; do put "$TEMPLATE/$f" "$f"; done \
  < <(cd "$TEMPLATE" && find addons scripts docs -type f ! -path '*/__pycache__/*' ! -name '*.uid' | sort)
merge_lines "$TEMPLATE/gitignore" .gitignore
merge_lines "$TEMPLATE/gitattributes" .gitattributes
put_block

if ! $DRY; then
  chmod +x "$PROJECT"/scripts/*.sh "$PROJECT"/scripts/spec_check.py "$PROJECT"/scripts/art/hfart.py
  mkdir -p "$PROJECT/.autopilot"
  echo "$PLUGIN" > "$PROJECT/.autopilot/plugin-root"
  if $CREATE; then
    (
      cd "$PROJECT"
      git rev-parse --is-inside-work-tree > /dev/null 2>&1 || git init -q -b main
      git lfs install --local > /dev/null 2>&1 || true
      git add -A && git commit -q -m "chore: new Godot game with bc-harness-games"
    ) && say "commit" "projeto criado" || say "AVISO" "o git nao commitou (falta user.name/user.email?)"
  fi
fi

[ "$DIFFERENT" -eq 0 ] || { echo; echo "$DIFFERENT arquivo(s) DIFERENTE(s) mantido(s); --force sobrescreve"; exit 2; }
