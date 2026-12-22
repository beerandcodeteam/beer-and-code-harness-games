#!/usr/bin/env bash
#
# autopilot.sh — do game-brief.md ao jogo exportado, sem ninguem no meio.
#
#   bash scripts/autopilot.sh                 roda (ou retoma) ate o fim
#   bash scripts/autopilot.sh --detach        o mesmo, em segundo plano
#   bash scripts/autopilot.sh status          onde esta
#   bash scripts/autopilot.sh tune "notas"    voce jogou: suas notas viram uma rodada de ajuste
#
# Opcoes: --dashboard (painel do ralph) · --rounds N (rodadas de polimento) ·
#         --redo ETAPA (refaz a etapa e tudo o que vem depois)
#
# Etapas, cada uma com commit; interrompeu, rode de novo e ele continua dali:
#   concept stories feel art tech phases   a spec, uma sessao por documento
#   assets     gera, olha e aprova a arte, dentro do teto do brief
#   build      ralph, fase a fase (duas passadas nas que falharem)
#   polish-N   mede e fotografa o jogo, um critico escreve o que falta para
#              ficar bom, o ralph implementa; para quando o critico libera
#   ship       suite completa, executaveis em build/ e RELATORIO.md
#
# Ambiente:
#   AUTOPILOT_MODEL     modelo das sessoes (default: o do seu Claude Code)
#   BC_GAMES_PLUGIN     raiz do plugin, se o autopilot nao achar sozinho
#   RALPH_*             valem para o ralph (ver scripts/ralph.sh --help)
#
# Exit: 0 terminou; 1 parou (a mensagem diz por que); 2 uso errado.

set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 2

AP=.autopilot
DONE="$AP/done"
TIMES="$AP/times.tsv"
SPEC_STAGES="concept stories feel art tech phases"
CMD=run; NOTES=""; ROUNDS=""; REDO=""; DETACH=0; RALPH_ARGS=()

while [ $# -gt 0 ]; do
  case "$1" in
    status) CMD=status; shift ;;
    tune) CMD=tune; NOTES="${2:-}"; [ -n "$NOTES" ] || { echo "autopilot: tune \"o que voce sentiu jogando\"" >&2; exit 2; }; shift 2 ;;
    --detach) DETACH=1; shift ;;
    --dashboard) RALPH_ARGS+=(--dashboard); shift ;;
    --rounds) ROUNDS="$2"; shift 2 ;;
    --redo) REDO="$2"; shift 2 ;;
    *) sed -n '3,33p' scripts/autopilot.sh | sed 's/^# \{0,1\}//'; [ "$1" = "-h" ] || [ "$1" = "--help" ] && exit 0; exit 2 ;;
  esac
done

mkdir -p "$AP/logs"
touch "$DONE"

if [ "$CMD" = status ]; then
  if { exec 7>> "$AP/lock"; } && flock -n 7; then echo "autopilot: parado"; else echo "autopilot: rodando"; fi
  echo "etapas prontas: $(tr '\n' ' ' < "$DONE")"
  [ -f "$AP/now" ] && echo "ultima atividade: $(cat "$AP/now")"
  [ -f .phases/manifest.txt ] && echo "fases do ralph: $(sort -u .phases/.progress 2> /dev/null | grep -c .) de $(grep -vc '^#' .phases/manifest.txt)"
  exit 0
fi

if [ "$DETACH" = 1 ]; then
  args=(); [ -n "$ROUNDS" ] && args+=(--rounds "$ROUNDS"); [ -n "$REDO" ] && args+=(--redo "$REDO")
  [ "$CMD" = tune ] && args=(tune "$NOTES" "${args[@]}")
  setsid nohup bash scripts/autopilot.sh "${args[@]}" > "$AP/run.log" 2>&1 < /dev/null &
  echo "autopilot em segundo plano (pid $!). Acompanhe: tail -f $AP/run.log · bash scripts/autopilot.sh status"
  echo "No WSL, deixe um terminal aberto: sem nenhum, o Windows desliga a maquina virtual."
  exit 0
fi

exec 7>> "$AP/lock"
flock -n 7 || { echo "autopilot: ja esta rodando neste projeto" >&2; exit 1; }

# ---------------------------------------------------------------- base

# do ralph vem a espera por limite de uso (detect_usage_limit, wait_for_reset)
set --
RALPH_LIB_ONLY=1
# shellcheck source=ralph.sh
source scripts/ralph.sh
unset RALPH_LIB_ONLY
set +e +u
ENGINE=claude
state_meta() { :; }

now() { date '+%d/%m %H:%M'; }
say() { echo "[$(now)] $*"; echo "[$(now)] $*" > "$AP/now"; }
die() { say "PAROU: $*"; echo "Resolva e rode de novo: bash scripts/autopilot.sh (continua daqui)"; exit 1; }
is_done() { grep -qxF "$1" "$DONE"; }
finish() {
  save "$1"
  echo "$1" >> "$DONE"
  printf '%s\t%s\n' "$1" "$(( $(date +%s) - STAGE_START ))" >> "$TIMES"
  say "$1: pronto em $(format_duration $(( $(date +%s) - STAGE_START )))"
}
start() { STAGE_START=$(date +%s); say "$1: comecando"; }
save() {
  [ -n "$(git status --porcelain)" ] || return 0
  git add -A && git commit -q -m "chore(autopilot): $1" || die "o git nao aceitou o commit da etapa $1"
}

# session NOME ARQUIVO-DO-PROMPT: uma sessao nova do claude, com espera por limite de uso.
session() {
  local log="$AP/logs/$1.jsonl" model=() reset
  [ -n "${AUTOPILOT_MODEL:-}" ] && model=(--model "$AUTOPILOT_MODEL")
  LIMIT_WAITS=0
  while true; do
    env -u CLAUDECODE claude --dangerously-skip-permissions "${model[@]}" -p --output-format stream-json --verbose \
      < "$2" > "$log" 2>&1 7>&-
    if reset=$(detect_usage_limit "$log"); then wait_for_reset "$reset"; continue; fi
    break
  done
  tail -n 1 "$log" | grep -q '"type":"result"' && ! tail -n 1 "$log" | grep -q '"is_error":true'
}

plugin_root() {
  local p
  for p in "${BC_GAMES_PLUGIN:-}" "$(cat "$AP/plugin-root" 2> /dev/null)"; do
    [ -n "$p" ] && [ -f "$p/skills/game-init-concept/SKILL.md" ] && { echo "$p"; return 0; }
  done
  p=$(find "$HOME/.claude/plugins" -path '*bc-harness-games*/skills/game-polish/SKILL.md' -printf '%T@ %p\n' 2> /dev/null | sort -rn | head -n 1 | cut -d' ' -f2-)
  [ -n "$p" ] && { dirname "$(dirname "$(dirname "$p")")"; return 0; }
  return 1
}

preamble() {
  cat << EOF
AUTONOMOUS MODE. Nobody will answer: this session is headless and ends when your turn ends.
- Read $PLUGIN/skills/$1/SKILL.md and carry it out, in the autonomous mode it describes.
- The developer already said everything in .spec/init/game-brief.md. Decide the rest yourself, as a senior
  game director would, and write the decision down where the skill says. Never leave a question open.
- Do not commit: the autopilot does. Do not run anything in the background.
EOF
}

# ---------------------------------------------------------------- etapas

stage_spec() { # documento
  local doc="$1" skill="game-init-$1" try problems prompt="$AP/logs/$1.prompt.txt"
  start "$doc"
  problems=$(python3 scripts/spec_check.py check "$doc" 2>&1) && { finish "$doc"; return 0; }
  for try in 1 2 3 4; do
    {
      preamble "$skill"
      if [ "$try" -gt 1 ]; then
        echo; echo "A previous session already wrote the document. Fix only these problems, found by"
        echo "python3 scripts/spec_check.py check $doc:"; echo "$problems"
      fi
    } > "$prompt"
    session "$doc-$try" "$prompt" || say "$doc: a sessao $try terminou com erro (ver $AP/logs/$doc-$try.jsonl)"
    problems=$(python3 scripts/spec_check.py check "$doc" 2>&1) && { finish "$doc"; return 0; }
    say "$doc: ainda com $(grep -c . <<< "$problems") problema(s)"
  done
  echo "$problems" | head -n 20
  die "a spec '$doc' nao passou na checagem em 4 sessoes"
}

HF="python3 scripts/art/hfart.py"
stage_assets() {
  start assets
  local round=0 rc before stuck=0 down=0 wait budget
  budget=$(grep -oE '^\*\*Art budget:\*\* [0-9]+' .spec/init/game-brief.md | grep -oE '[0-9]+$')
  if [ "${budget:-0}" -eq 0 ]; then
    say "assets: teto zero, tudo desenhado em codigo"
  elif ! $HF doctor > "$AP/logs/art-doctor.log" 2>&1; then
    # a pessoa saiu: melhor um jogo com arte em codigo do que um run parado
    say "assets: Higgsfield indisponivel, arte desenhada em codigo"; grep '^NO' "$AP/logs/art-doctor.log"
    echo "Higgsfield indisponivel: $(grep '^NO' "$AP/logs/art-doctor.log" | tr '\n' ';')" > "$AP/art-problem"
  else
    while [ "$round" -lt 40 ]; do
      round=$((round + 1))
      before=$($HF reviewing)
      if [ -n "$before" ]; then
        say "assets: revisando $(grep -c '^ART-' <<< "$before") resultado(s)"
        { preamble game-art; echo; echo "Do only the review step. Waiting for a verdict:"; echo; echo "$before"; } > "$AP/logs/art-$round.prompt.txt"
        session "art-$round" "$AP/logs/art-$round.prompt.txt"
        if [ "$($HF reviewing)" = "$before" ]; then
          stuck=$((stuck + 1)); [ "$stuck" -ge 3 ] && { say "assets: o revisor travou, encerrando a arte"; break; }
        else stuck=0; fi
        git add -A && git commit -q -m "art: round $round" 2> /dev/null
        continue
      fi
      say "assets: gerando ($($HF budget))"
      $HF batch --yes > "$AP/logs/art-batch-$round.log" 2>&1; rc=$?
      grep '^PROBLEM' "$AP/logs/art-batch-$round.log"
      [ "$rc" -eq 5 ] && break
      if [ "$rc" -eq 6 ]; then # o servico recusou tudo: espera antes de desistir da arte
        down=$((down + 1)); [ "$down" -gt 4 ] && { echo "Higgsfield parou de responder: $(grep -m1 '^PROBLEM' "$AP/logs/art-batch-$round.log")" > "$AP/art-problem"; break; }
        wait=$(cut -d' ' -f"$down" <<< "${AUTOPILOT_ART_WAITS:-60 120 300 600}")
        say "assets: o Higgsfield nao aceitou nenhum pedido; nova tentativa em $wait s"; sleep "$wait"
        continue
      fi
      down=0
      [ "$rc" -eq 4 ] && { say "assets: teto de creditos atingido"; break; }
      [ "$rc" -eq 0 ] || { stuck=$((stuck + 1)); [ "$stuck" -ge 3 ] && break; }
    done
  fi
  $HF settle | tee -a "$AP/logs/art-settle.log"
  bash scripts/gd.sh import > /dev/null 2>&1
  finish assets
}

progress() { sort -u .phases/.progress 2> /dev/null | grep -c .; }

# Roda o ralph num arquivo de fases, com uma segunda passada nas que falharem.
# Em FAILED ficam os titulos das que nao fecharam.
FAILED=""
build() { # nome arquivo
  local pass rc first
  bash scripts/gd.sh import > /dev/null 2>&1
  save "before $1"
  for pass in 1 2; do
    say "$1: ralph, passada $pass"
    bash scripts/ralph.sh --keep-going "${RALPH_ARGS[@]}" "$2" 2>&1 7>&- | tee "$AP/logs/$1-ralph-$pass.log"
    rc=${PIPESTATUS[0]}
    rm -rf "$AP/logs/$1-phases-$pass"; cp -r .phases/logs "$AP/logs/$1-phases-$pass" 2> /dev/null
    save "leftovers of $1"
    if [ "$pass" = 1 ]; then
      grep -q 'fases extraidas' "$AP/logs/$1-ralph-1.log" || die "o ralph nao comecou (ver $AP/logs/$1-ralph-1.log)"
    fi
    [ "$rc" -eq 0 ] && break
    [ "$rc" -eq 3 ] && die "o ralph parou por arte pendente (ver $AP/logs/$1-ralph-$pass.log)"
  done
  FAILED=""
  while IFS='|' read -r first _n title; do
    grep -qxF "$first" .phases/.progress 2> /dev/null || FAILED+="- $title"$'\n'
  done < <(grep -v '^#' .phases/manifest.txt)
  printf '%s' "$FAILED" > "$AP/failed-$1"
  [ "$(progress)" -gt 0 ] || die "nenhuma fase de $1 fechou (ver $AP/logs/)"
}

stage_build() { start build; build build .spec/init/game-phases.md; finish build; }

# Tudo o que da para medir e fotografar do jogo, em $1. Nao falha: vira evidencia.
evidence() {
  local out="$1"; rm -rf "$out"; mkdir -p "$out"
  say "medindo o jogo inteiro"
  bash scripts/gd.sh test --tier all > "$out/tests.txt" 2>&1; echo "exit $?" >> "$out/tests.txt"
  bash scripts/gd.sh feel --out "$out/feel" > "$out/feel.txt" 2>&1; echo "exit $?" >> "$out/feel.txt"
  bash scripts/gd.sh soak --out "$out/soak" > "$out/soak.txt" 2>&1; echo "exit $?" >> "$out/soak.txt"
  python3 scripts/spec_check.py shots .spec/init/game-phases.md .spec/polish/*/PHASES.md > "$out/shots.tsv" 2> /dev/null
  [ -s "$out/shots.tsv" ] && bash scripts/gd.sh shots --list "$out/shots.tsv" --out "$out/shots" > "$out/shots.txt" 2>&1
  save "assets imported while measuring"
}
all_green() { ! grep -hE '^exit [^0]' "$1"/tests.txt "$1"/feel.txt "$1"/soak.txt > /dev/null; }

# Uma rodada: critico + ralph. SHIPPED=1 quando o critico libera com tudo verde.
SHIPPED=0
polish_round() { # nome notas
  local name="$1" dir=".spec/polish/$1" ev="$AP/$1" try problems=""
  start "$name"
  mkdir -p "$dir"
  if [ ! -f "$dir/PHASES.md" ] || ! python3 scripts/spec_check.py check-phases "$dir/PHASES.md" > /dev/null; then
    evidence "$ev"
    for try in 1 2 3; do
      {
        preamble game-polish
        echo
        echo "Round: $name. Write $dir/REVIEW.md and, unless the verdict is ship, $dir/PHASES.md."
        echo "Evidence, measured just now: $ev/ (tests.txt, feel.txt, soak.txt, shots.txt and the images in feel/, soak/, shots/)."
        cat "$AP"/failed-* 2> /dev/null | grep . | sed '1i Phases that never went green, look at them first:'
        [ -n "$2" ] && { echo; echo "The developer played the game and said (their words outrank every measure):"; echo "$2"; }
        all_green "$ev" || echo "Some gates above are red (exit != 0): this round cannot ship."
        [ -n "$problems" ] && { echo; echo "Your previous attempt has these problems, fix them:"; echo "$problems"; }
      } > "$AP/logs/$name-$try.prompt.txt"
      session "$name-$try" "$AP/logs/$name-$try.prompt.txt"
      if grep -qE '^\*\*Verdict:\*\* ship' "$dir/REVIEW.md" 2> /dev/null; then
        if [ -z "$2" ] && all_green "$ev"; then SHIPPED=1; rm -f "$dir/PHASES.md"; finish "$name"; return 0; fi
        problems="the verdict cannot be ship: a gate is red or the developer asked for changes"; continue
      fi
      problems=$(python3 scripts/spec_check.py check-phases "$dir/PHASES.md" 2>&1) && break
    done
    if ! python3 scripts/spec_check.py check-phases "$dir/PHASES.md"; then
      say "$name: o critico nao escreveu um plano valido, seguindo sem ele"; rm -f "$dir/PHASES.md"; finish "$name"; return 1
    fi
    rm -f "$AP"/failed-*
  fi
  build "$name" "$dir/PHASES.md"
  finish "$name"
}

stage_ship() {
  start ship
  local ev="$AP/ship" exports="sem export_presets.cfg" total
  evidence "$ev"
  if [ -f export_presets.cfg ]; then
    [ -d "${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates" ] || bash scripts/gd.sh setup --templates > "$AP/logs/templates.log" 2>&1
    exports=$(bash scripts/gd.sh export 2>&1)
  fi
  total=$(awk -F'\t' '{ s += $2 } END { print s + 0 }' "$TIMES")
  {
    echo "# $(sed -n '1s/^# \(.*\) — Game Brief$/\1/p' .spec/init/game-brief.md) — Relatorio do autopilot"
    echo
    echo "Tempo de trabalho: $(format_duration "$total"). $($HF budget 2> /dev/null)"
    echo
    echo "## Jogar"
    echo
    echo '```'; echo "bash scripts/gd.sh play"; echo "$exports"; echo '```'
    echo
    echo "Nao gostou de algo? \`bash scripts/autopilot.sh tune \"o que voce sentiu\"\`"
    echo
    echo "## Gates finais"
    echo
    echo "| Gate | Resultado |"; echo "|---|---|"
    for g in tests feel soak; do
      echo "| $g | $(grep -qx 'exit 0' "$ev/$g.txt" && echo verde || echo "**vermelho**, ver $ev/$g.txt") |"
    done
    if cat "$AP"/failed-* 2> /dev/null | grep -q .; then
      echo; echo "## Ficou para tras"; echo; echo "Fases que nao passaram nos gates (o codigo parcial esta no jogo):"; echo; cat "$AP"/failed-*
    fi
    echo; echo "## Arte"; echo
    [ -f "$AP/art-problem" ] && cat "$AP/art-problem" && echo
    $HF list 2> /dev/null | awk 'NR > 1 { n[$3]++ } END { for (s in n) printf "- %s: %d\n", s, n[s] }'
    echo; echo "## Rodadas de polimento"; echo
    grep -HE '^\*\*(Verdict|Score):\*\*' .spec/polish/*/REVIEW.md 2> /dev/null | sed 's#.spec/polish/\([^/]*\)/REVIEW.md:#- \1: #' 
    echo; echo "## Tempo por etapa"; echo
    while IFS=$'\t' read -r s t; do echo "- $s: $(format_duration "$t")"; done < "$TIMES"
  } > RELATORIO.md
  finish ship
  say "FIM. Leia RELATORIO.md e jogue: bash scripts/gd.sh play"
}

# ---------------------------------------------------------------- run

[ -f project.godot ] || die "aqui nao ha projeto Godot. Rode /bc-harness-games:game-init"
[ -f .spec/init/game-brief.md ] || die "falta .spec/init/game-brief.md. Rode /bc-harness-games:game-init e descreva o jogo"
command -v claude > /dev/null || die "claude nao esta no PATH"
git rev-parse --is-inside-work-tree > /dev/null 2>&1 || die "precisa de um repositorio git"
grep -qxF '/.autopilot/' "$(git rev-parse --git-path info/exclude)" 2> /dev/null || echo '/.autopilot/' >> "$(git rev-parse --git-path info/exclude)"
PLUGIN=$(plugin_root) || die "nao achei o plugin bc-harness-games. Rode /bc-harness-games:game-setup"
bash scripts/gd.sh doctor > "$AP/logs/doctor.log" 2>&1 || { cat "$AP/logs/doctor.log"; die "ambiente incompleto"; }
problems=$(python3 scripts/spec_check.py check brief) || { echo "$problems"; die "o game-brief.md tem problemas"; }

if [ -n "$REDO" ]; then
  grep -qxF "$REDO" "$DONE" || die "a etapa '$REDO' ainda nao rodou"
  sed -i "/^$REDO\$/,\$d" "$DONE"
  case " $SPEC_STAGES " in *" $REDO "*) rm -f ".spec/init/$(python3 scripts/spec_check.py status | awk -v d="$REDO" '$1 == d { print $2 }')" ;; esac
  case "$REDO" in polish-*) for i in $(seq "${REDO#polish-}" 99); do rm -rf ".spec/polish/polish-$i"; done ;; esac
fi

if [ "$CMD" = tune ]; then
  is_done build || die "ainda nao ha jogo para ajustar: rode o autopilot ate o fim primeiro"
  n=$(($(ls -d .spec/polish/tune-* 2> /dev/null | wc -l) + 1))
  polish_round "tune-$n" "$NOTES"
  sed -i '/^ship$/d' "$DONE"
  stage_ship
  exit 0
fi

save "brief"
for s in $SPEC_STAGES; do is_done "$s" || stage_spec "$s"; done
is_done assets || stage_assets
is_done build || stage_build

[ -n "$ROUNDS" ] || ROUNDS=$(grep -oE '^\*\*Polish rounds:\*\* [0-9]+' .spec/init/game-brief.md | grep -oE '[0-9]+$')
for i in $(seq 1 "${ROUNDS:-3}"); do
  if is_done "polish-$i"; then
    grep -qE '^\*\*Verdict:\*\* ship' ".spec/polish/polish-$i/REVIEW.md" 2> /dev/null && break
    continue
  fi
  polish_round "polish-$i" ""
  [ "$SHIPPED" = 1 ] && break
done
is_done ship && { say "nada a fazer: o jogo esta pronto (RELATORIO.md)"; exit 0; }
stage_ship
