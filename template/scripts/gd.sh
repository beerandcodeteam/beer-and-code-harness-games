#!/usr/bin/env bash
#
# gd.sh — porta unica para o Godot neste projeto. O ralph, o autopilot, os
# agentes e voce usam os mesmos comandos.
#
#   bash scripts/gd.sh setup [--templates] [--python]   baixa o Godot da versao fixada em
#                                scripts/godot.version (e templates de export; venv da arte)
#   bash scripts/gd.sh doctor    o que esta pronto e o que falta
#   bash scripts/gd.sh import    reimporta assets e classes, so se algo mudou
#   bash scripts/gd.sh test [--tier unit|sim|e2e|all] [--filter REGEX] [--jobs N] [--no-cache] [arquivo...]
#   bash scripts/gd.sh feel [--no-frames] [--spec ARQ] [--out DIR] [FP-n...]   sem IDs = todos
#   bash scripts/gd.sh shots --list ARQ.tsv [--out DIR]
#   bash scripts/gd.sh shot CENA [CAMERA] [SEGUNDOS]    um screenshot avulso em .phases/shots/
#   bash scripts/gd.sh soak [--seeds N] [--seconds S] [--out DIR] [--no-frames]
#   bash scripts/gd.sh assets [--preview] [--only=ART-n,...]   monta SpriteFrames/cenas animadas de ArtSource/build.json
#   bash scripts/gd.sh export [--debug]     executaveis em build/
#   bash scripts/gd.sh play [cena]          joga
#   bash scripts/gd.sh run -- <args>        godot cru, no projeto
#
# Velocidade: --fixed-fps simula o tempo em vez de espera-lo (10 s de fisica
# rodam em milissegundos), os testes sao divididos entre processos e uma arvore
# ja validada nao roda de novo (cache em .phases/test-cache).
#
# Exit: 0 verde; 1 vermelho; 2 uso errado; 127 Godot ausente.
#
# Ambiente:
#   GODOT             binario a usar no lugar do instalado pelo setup
#   HARNESS_JOBS      processos em paralelo (default: metade dos nucleos, max. 8)
#   HARNESS_DISPLAY   auto (default) | none: sem tela, os gates rodam sem imagens
#   HARNESS_GPU       auto (default) | 0: no WSL, usa a GPU do Windows quando o
#                     projeto renderiza com gl_compatibility

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 2

GAMES_HOME="${BC_GAMES_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/bc-harness-games}"
VERSION="$(tr -d '[:space:]' < scripts/godot.version 2> /dev/null || echo 4.7.2-stable)"
RELEASES="https://github.com/godotengine/godot/releases/download"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/gd.XXXXXX")"
XVFB_PID=""
WINDOW_ARGS=()

cleanup() {
  [ -n "$XVFB_PID" ] && kill "$XVFB_PID" 2> /dev/null
  rm -rf "$TMP"
}
trap cleanup EXIT

die() { echo "gd: $*" >&2; exit 2; }

jobs_default() {
  local n
  n=$(( $(nproc 2> /dev/null || echo 2) / 2 ))
  [ "$n" -lt 1 ] && n=1
  [ "$n" -gt 8 ] && n=8
  echo "${HARNESS_JOBS:-$n}"
}

# --- binario -------------------------------------------------------------

godot_bin() {
  if [ -n "${GODOT:-}" ]; then echo "$GODOT"; return 0; fi
  local own="$GAMES_HOME/godot/$VERSION/godot"
  if [ -x "$own" ]; then echo "$own"; return 0; fi
  # um godot do sistema so serve se for da mesma linha (4.7.x)
  local b
  for b in godot godot4; do
    if command -v "$b" > /dev/null 2>&1; then
      case "$("$b" --version 2> /dev/null)" in
        "$(cut -d. -f1,2 <<< "$VERSION")".*) command -v "$b"; return 0 ;;
      esac
    fi
  done
  return 1
}

need_godot() {
  G="$(godot_bin)" || { echo "gd: Godot $VERSION nao encontrado. Rode: bash scripts/gd.sh setup" >&2; exit 127; }
  [ -f project.godot ] || die "project.godot nao esta em $ROOT"
}

# user:// proprio por processo: testes em paralelo nao disputam o mesmo save.
isolated() {
  local box="$1"; shift
  mkdir -p "$TMP/$box"
  XDG_DATA_HOME="$TMP/$box/data" XDG_CONFIG_HOME="$TMP/$box/config" XDG_CACHE_HOME="$TMP/$box/cache" "$@"
}

# guard ARQ-RESULTADO LIMITE-S headless|same COMANDO...
# Vigia um Godot. A camada grafica do WSL as vezes trava um processo (raro, sem
# erro): sem isto, um gate de 2 s viraria 5 min de espera ou uma sessao de
# correcao a toa. Travado = 10 s sem gastar CPU; lento mas trabalhando continua.
# Com resultado gravado, encerra e segue; sem resultado, repete uma vez.
cpu_of() { awk '{ sub(/.*[)] /, ""); print $12 + $13 }' "/proc/$1/stat" 2> /dev/null || echo 0; }
guard() {
  local result="$1" limit="$2" again="$3" try pid tick cpu last idle rc
  shift 3
  for try in 1 2; do
    "$@" &
    pid=$!; tick=0; last=-1; idle=0; rc=""
    while kill -0 "$pid" 2> /dev/null; do
      sleep 0.1; tick=$((tick + 1))
      [ $((tick % 10)) -eq 0 ] || continue
      cpu="$(cpu_of "$pid")"
      if [ $((cpu - last)) -le 2 ]; then idle=$((idle + 1)); else idle=0; fi
      last=$cpu
      if [ "$idle" -ge 10 ]; then rc=125; elif [ "$tick" -ge $((limit * 10)) ]; then rc=124; else continue; fi
      kill -9 "$pid" 2> /dev/null
      break
    done
    wait "$pid" 2> /dev/null || rc="${rc:-$?}"
    if [ "$rc" = 125 ] && [ ! -s "$result" ] && [ "$try" = 1 ]; then
      echo "gd: o Godot travou sem usar CPU; repetindo ($again)"
      if [ "$again" = headless ] && [ "$2" = "--display-driver" ]; then
        set -- "$1" --headless "${@:$((2 + ${#WINDOW_ARGS[@]}))}"
      fi
      continue
    fi
    [ "$rc" = 124 ] && echo "gd: passou de $limit s e foi encerrado (laco infinito?)"
    return "${rc:-0}"
  done
}

# --- tela para os gates com imagem -----------------------------------------

# Preferencia: Xvfb (nada aparece no seu desktop). Sem ele, a tela do WSLg/X11
# com a janela posicionada fora da area visivel. Sem tela nenhuma: headless.
#
# O Xvfb nao e so estetica: com a tela do Windows apagada ou bloqueada o WSLg
# atende devagar, e um gate de 5 s passa a levar minutos.
have_xvfb() { [ -n "$(command -v Xvfb)" ] || { [ -x "$GAMES_HOME/xvfb/usr/bin/Xvfb" ] && unshare -rm true 2> /dev/null; }; }

xvfb() {
  if [ -n "$(command -v Xvfb)" ]; then exec Xvfb "$@"; fi
  # copia local, sem root: o Xvfb so procura o xkbcomp em /usr/bin, entao ele
  # ganha um /usr/bin proprio num namespace que so ele ve
  exec unshare -rm sh -c 'mount -t overlay overlay -o "lowerdir=$0/usr/bin:/usr/bin" /usr/bin || exit 1
    LIBS=$(echo "$0"/usr/lib/*-linux-gnu); export LD_LIBRARY_PATH="$LIBS"; exec /usr/bin/Xvfb "$@"' "$GAMES_HOME/xvfb" "$@"
}

use_display() {
  [ "${HARNESS_DISPLAY:-auto}" = "none" ] && return 1
  if have_xvfb; then
    local n log="$TMP/xvfb.log"
    for n in 91 92 93 94 95 96 97 98; do
      if [ -w /tmp/.X11-unix ] && ! grep -q ' /tmp/.X11-unix .*ro[, ]' /proc/mounts; then
        xvfb ":$n" -screen 0 1920x1080x24 -nolisten tcp > "$log" 2>&1 &
        XVFB_PID=$!; DISPLAY_TRY=":$n"
      else
        # WSLg monta /tmp/.X11-unix so leitura: o Xvfb atende por TCP, e so
        # aceita conexoes desta maquina (sem -ac)
        xvfb ":$n" -screen 0 1920x1080x24 -listen tcp -nolisten unix > "$log" 2>&1 &
        XVFB_PID=$!; DISPLAY_TRY="127.0.0.1:$n"
      fi
      sleep 1
      if kill -0 "$XVFB_PID" 2> /dev/null; then
        export DISPLAY="$DISPLAY_TRY"; unset WAYLAND_DISPLAY
        WINDOW_ARGS=(--display-driver x11 --audio-driver Dummy --disable-vsync)
        gpu_env; return 0
      fi
      XVFB_PID=""
    done
  fi
  if [ -n "${DISPLAY:-}" ]; then
    WINDOW_ARGS=(--display-driver x11 --audio-driver Dummy --disable-vsync --position 20000,20000)
    gpu_env; return 0
  fi
  return 1
}

gpu_env() {
  [ "${HARNESS_GPU:-auto}" = "0" ] && return 0
  [ -e /dev/dxg ] && [ -d /usr/lib/wsl/lib ] || return 0
  grep -q '^renderer/rendering_method="gl_compatibility"' project.godot 2> /dev/null || return 0
  export GALLIUM_DRIVER="${GALLIUM_DRIVER:-d3d12}"
}

# --- import ------------------------------------------------------------------

# Assinatura do que o Godot enxerga. Nao depende do git nem do mtime.
tree_sig() {
  find . \( -name .git -o -name .godot -o -name .phases -o -name .autopilot -o -name .spec -o -name build \
            -o -name ArtSource -o -name docs -o -name scripts -o -name .claude \) -prune -o -type f \
         \( -name '*.gd' -o -name '*.tscn' -o -name '*.tres' -o -name '*.res' -o -name '*.gdshader' -o -name '*.gdshaderinc' \
            -o -name '*.png' -o -name '*.jpg' -o -name '*.webp' -o -name '*.svg' -o -name '*.glb' -o -name '*.gltf' \
            -o -name '*.wav' -o -name '*.ogg' -o -name '*.mp3' -o -name '*.ttf' -o -name '*.otf' -o -name '*.json' \
            -o -name '*.csv' -o -name '*.cfg' -o -name 'project.godot' \) -print0 \
    | sort -z | xargs -0 -r sha256sum | sha256sum | cut -c1-20
}

do_import() {
  local sig out
  mkdir -p .phases .godot
  exec 8> .phases/import.lock
  command -v flock > /dev/null 2>&1 && flock 8
  sig="$(tree_sig)"
  if [ "$(cat .godot/harness-import.sig 2> /dev/null)" != "$sig" ]; then
    out="$TMP/import.log"
    timeout 1200 "$G" --headless --import > "$out" 2>&1
    # classes novas (class_name) so ficam registradas no fim da primeira passada
    if grep -qE 'SCRIPT ERROR|Parse Error' "$out"; then timeout 1200 "$G" --headless --import > "$out" 2>&1; fi
    cp "$out" .phases/import.log
    tree_sig > .godot/harness-import.sig
  fi
  exec 8>&-
}

# --- testes --------------------------------------------------------------------

cmd_test() {
  local tiers="unit,sim" filter="" jobs cache=1 files=()
  jobs="$(jobs_default)"
  while [ $# -gt 0 ]; do
    case "$1" in
      --tier) case "$2" in all) tiers="unit,sim,e2e" ;; *) tiers="$2" ;; esac; shift 2 ;;
      --filter) filter="$2"; shift 2 ;;
      --jobs) jobs="$2"; shift 2 ;;
      --no-cache) cache=0; shift ;;
      -*) die "test: opcao desconhecida: $1" ;;
      *) files+=("${1#./}"); shift ;;
    esac
  done
  if [ ${#files[@]} -gt 0 ]; then
    filter="$(printf '%s\n' "${files[@]}" | sed 's/[.]/\\./g' | paste -sd'|' -)"
    case "$filter" in *tests/e2e/*) tiers="unit,sim,e2e" ;; esac
  fi
  need_godot
  local t0 sig key n i
  t0=$(date +%s%N)
  do_import
  sig="$(tree_sig)"; key=".phases/test-cache/$sig.${tiers//,/-}"
  if [ -z "$filter" ] && [ "$cache" = 1 ] && [ -f "$key" ]; then
    cat "$key"; echo "testes: VERDE (cache: nada mudou desde o ultimo verde)"; return 0
  fi

  n=$(find $(sed 's#[^,]*#tests/&#g; s#,# #g' <<< "$tiers") -name 'test_*.gd' 2> /dev/null | wc -l)
  [ "$jobs" -gt "$n" ] && jobs=$n
  [ "$jobs" -lt 1 ] && jobs=1
  local pids=() lint
  for ((i = 0; i < jobs; i++)); do
    lint=(); [ "$i" -eq 0 ] && [ -z "$filter" ] && lint=(--lint)
    isolated "t$i" guard "$TMP/r$i.tsv" "${HARNESS_TEST_TIMEOUT:-900}" same "$G" --headless --fixed-fps 60 res://addons/harness/test_runner.tscn -- \
      --tiers="$tiers" --filter="$filter" --shard="$i/$jobs" --report="$TMP/r$i.tsv" "${lint[@]}" \
      > "$TMP/r$i.log" 2>&1 < /dev/null &
    pids+=($!)
  done
  local crash=0
  for ((i = 0; i < jobs; i++)); do
    wait "${pids[$i]}"
    if [ ! -f "$TMP/r$i.tsv" ]; then
      crash=1
      echo "processo de teste $i morreu sem relatorio. Fim do log:"
      tail -n 40 "$TMP/r$i.log" | sed 's/^/   /'
    fi
  done
  cat "$TMP"/r*.tsv 2> /dev/null > "$TMP/all.tsv"
  local total failed
  total=$(grep -vc $'\tlint::' "$TMP/all.tsv"); failed=$(grep -c '^FAIL' "$TMP/all.tsv")
  mkdir -p .phases/test-reports; cp "$TMP/all.tsv" .phases/test-reports/last.tsv
  awk -F'\t' '$1 == "FAIL" { printf "FALHOU %s\n       %s\n", $3, $4 }' "$TMP/all.tsv"
  {
    echo "testes: $total em $jobs processo(s), $(( ($(date +%s%N) - t0) / 1000000 )) ms, falhas: $failed"
    sort -t$'\t' -k2,2nr "$TMP/all.tsv" | awk -F'\t' '$2 > 1000 && n++ < 5 { printf "  lento: %5d ms  %s\n", $2, $3 }'
  } | tee "$TMP/summary"
  if [ "$crash" = 1 ] || [ "$failed" -gt 0 ]; then echo "testes: VERMELHO"; return 1; fi
  if [ "$total" -eq 0 ] && [ -n "$filter" ]; then echo "testes: VERMELHO (o filtro '$filter' nao casou com nenhum teste)"; return 1; fi
  if [ -z "$filter" ]; then mkdir -p .phases/test-cache; cp "$TMP/summary" "$key"; fi
  echo "testes: VERDE"
}

# --- feel ------------------------------------------------------------------------

cmd_feel() {
  local spec=".spec/init/game-feel.md" out=".phases/feel" frames=1 ids=() jobs id
  while [ $# -gt 0 ]; do
    case "$1" in
      --no-frames) frames=0; shift ;;
      --spec) spec="$2"; shift 2 ;;
      --out) out="$2"; shift 2 ;;
      --all) shift ;;
      FP-*) ids+=("$1"); shift ;;
      *) die "feel: argumento desconhecido: $1" ;;
    esac
  done
  [ -f "$spec" ] || die "feel: $spec nao existe"
  need_godot
  do_import
  [ ${#ids[@]} -gt 0 ] || mapfile -t ids < <(grep -oE '^### FP-[0-9]+' "$spec" | cut -c5-)
  [ ${#ids[@]} -gt 0 ] || die "feel: nenhuma probe FP-n em $spec"
  mkdir -p "$out"
  local args=(--headless)
  if [ "$frames" = 1 ]; then
    if use_display; then args=("${WINDOW_ARGS[@]}")
    else echo "feel: sem tela — so as medidas, sem tira de quadros"; fi
  fi
  jobs="$(jobs_default)"; [ "$jobs" -gt 4 ] && jobs=4
  spec="$(realpath "$spec")"; out="$(realpath "$out")"
  for id in "${ids[@]}"; do
    while [ "$(jobs -rp | grep -vxc "${XVFB_PID:-x}")" -ge "$jobs" ]; do sleep 0.05; done
    rm -f "$out/$id".*
    isolated "$id" guard "$out/$id.tsv" "${HARNESS_FEEL_TIMEOUT:-300}" headless "$G" "${args[@]}" --fixed-fps 60 res://addons/harness/feel_probe.tscn -- \
      --spec="$spec" --id="$id" --out="$out" > "$out/$id.log" 2>&1 < /dev/null &
  done
  while [ "$(jobs -rp | grep -vxc "${XVFB_PID:-x}")" -gt 0 ]; do sleep 0.05; done
  local red=0 title
  for id in "${ids[@]}"; do
    title="$(grep -m1 -E "^### $id: " "$spec" | cut -d: -f2-)"
    if [ ! -s "$out/$id.tsv" ]; then
      red=1; echo "FALHOU $id$title: a probe morreu sem resultado. Fim do log:"
      tail -n 20 "$out/$id.log" | sed 's/^/   /'
      continue
    fi
    if grep -q $'\tFAIL$' "$out/$id.tsv"; then red=1; echo "FALHOU $id$title"; else echo "OK     $id$title"; fi
    awk -F'\t' '{ printf "   %-4s %-34s %-14s %s\n", ($4 == "PASS" ? "ok" : "FAIL"), $1, $2, $3 }' "$out/$id.tsv"
  done
  [ "$red" = 0 ] && echo "feel: VERDE" || echo "feel: VERMELHO (tiras de quadros e amostras em $out/)"
  return "$red"
}

# --- screenshots -------------------------------------------------------------------

cmd_shots() {
  local list="" out=".phases/shots" rc=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --list) list="$2"; shift 2 ;;
      --out) out="$2"; shift 2 ;;
      *) die "shots: argumento desconhecido: $1" ;;
    esac
  done
  [ -f "$list" ] || die "shots: --list ARQ.tsv (id TAB cena TAB camera TAB segundos)"
  need_godot
  do_import
  mkdir -p "$out"; rm -f "$out/report.tsv"
  use_display || { echo "shots: sem tela (DISPLAY vazio e Xvfb ausente): screenshots impossiveis"; return 1; }
  isolated shots guard "$out/report.tsv" "${HARNESS_SHOTS_TIMEOUT:-600}" same "$G" "${WINDOW_ARGS[@]}" --fixed-fps 60 res://addons/harness/shots.tscn -- \
    --list="$(realpath "$list")" --out="$(realpath "$out")" > "$out/shots.log" 2>&1 < /dev/null || true
  if [ ! -s "$out/report.tsv" ]; then echo "shots: nenhum relatorio. Fim do log:"; tail -n 30 "$out/shots.log"; return 1; fi
  awk -F'\t' '{ printf "%-5s %s  %s\n", $2, $1, $5 }' "$out/report.tsv"
  grep -q $'\tFAIL\t' "$out/report.tsv" && rc=1
  return "$rc"
}

cmd_soak() {
  local seeds=3 seconds=120 out=".phases/soak" frames=1 i red=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --seeds) seeds="$2"; shift 2 ;;
      --seconds) seconds="$2"; shift 2 ;;
      --out) out="$2"; shift 2 ;;
      --no-frames) frames=0; shift ;;
      *) die "soak: argumento desconhecido: $1" ;;
    esac
  done
  need_godot
  do_import
  mkdir -p "$out"; out="$(realpath "$out")"
  local pids=() args
  if [ "$frames" = 1 ]; then use_display || frames=0; fi
  for ((i = 1; i <= seeds; i++)); do
    # so a primeira semente grava imagens: as outras rodam muito mais rapido
    if [ "$i" -eq 1 ] && [ "$frames" = 1 ]; then args=("${WINDOW_ARGS[@]}"); else args=(--headless); fi
    rm -f "$out/soak-$i.tsv"
    isolated "s$i" guard "$out/soak-$i.tsv" "${HARNESS_SOAK_TIMEOUT:-900}" headless "$G" "${args[@]}" --fixed-fps 60 res://addons/harness/soak.tscn -- \
      --seed="$i" --seconds="$seconds" --out="$out" > "$out/soak-$i.log" 2>&1 < /dev/null &
    pids+=($!)
  done
  for i in "${pids[@]}"; do wait "$i"; done
  for ((i = 1; i <= seeds; i++)); do
    if [ ! -s "$out/soak-$i.tsv" ]; then
      red=1; echo "FALHOU soak semente $i: travou ou morreu. Fim do log:"; tail -n 20 "$out/soak-$i.log" | sed 's/^/   /'; continue
    fi
    if grep -q $'\tFAIL$' "$out/soak-$i.tsv"; then red=1; echo "FALHOU soak semente $i"; else echo "OK     soak semente $i ($seconds s simulados)"; fi
    awk -F'\t' '{ printf "   %-4s %-18s %s  %s\n", ($4 == "PASS" ? "ok" : "FAIL"), $1, $2, $3 }' "$out/soak-$i.tsv"
  done
  return "$red"
}

cmd_assets() {
  local preview=0 only=""
  while [ $# -gt 0 ]; do
    case "$1" in --preview) preview=1 ;; --only=*) only="${1#--only=}" ;; *) die "assets: argumento desconhecido: $1" ;; esac
    shift
  done
  need_godot
  [ -f ArtSource/build.json ] || { echo "assets: ArtSource/build.json nao existe (nada a montar)"; return 0; }
  do_import
  local rc=0
  timeout 900 "$G" --headless res://addons/harness/build_assets.tscn -- --build="$ROOT/ArtSource/build.json" > "$TMP/assets.log" 2>&1 < /dev/null || rc=$?
  grep -E '^\[assets\]' "$TMP/assets.log"
  if [ "$rc" -ne 0 ]; then tail -n 40 "$TMP/assets.log"; return 1; fi
  do_import
  if [ "$preview" = 1 ]; then
    use_display || { echo "assets: sem tela, sem previews"; return 0; }
    timeout 900 "$G" "${WINDOW_ARGS[@]}" --fixed-fps 60 res://addons/harness/build_assets.tscn -- \
      --build="$ROOT/ArtSource/build.json" --preview --only="$only" --root="$ROOT" > "$TMP/preview.log" 2>&1 < /dev/null || { tail -n 40 "$TMP/preview.log"; return 1; }
    grep -E '^\[assets\]' "$TMP/preview.log"
  fi
}

# --- export --------------------------------------------------------------------------

templates_dir() { echo "${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates/${VERSION/-/.}"; }

cmd_export() {
  local mode=--export-release preset path rc=0 name
  [ "${1:-}" = "--debug" ] && mode=--export-debug
  need_godot
  [ -f export_presets.cfg ] || die "export: export_presets.cfg nao existe"
  [ -d "$(templates_dir)" ] || { echo "export: faltam os templates. Rode: bash scripts/gd.sh setup --templates"; return 1; }
  do_import
  while IFS=$'\t' read -r preset path; do
    mkdir -p "$(dirname "$path")"
    rm -f "$path"
    timeout 1200 "$G" --headless "$mode" "$preset" "$path" > "$TMP/export.log" 2>&1 < /dev/null
    if [ -s "$path" ]; then echo "OK     $preset -> $path ($(du -h "$path" | cut -f1))"
    else rc=1; echo "FALHOU $preset. Fim do log:"; tail -n 25 "$TMP/export.log" | sed 's/^/   /'; fi
  done < <(awk -F'"' '/^name=/ { n = $2 } /^export_path=/ && $2 != "" { print n "\t" $2 }' export_presets.cfg)
  return "$rc"
}

# --- setup -----------------------------------------------------------------------------

fetch() { curl -fL --retry 3 --progress-bar -o "$2" "$1"; }

check_sha() {
  local file="$1" name="$2" want
  want="$(curl -fsSL "$RELEASES/$VERSION/SHA512-SUMS.txt" | awk -v n="$name" '$2 == n { print $1 }')"
  [ -n "$want" ] || { echo "gd: sem checksum publicado para $name"; return 1; }
  [ "$(sha512sum "$file" | cut -d' ' -f1)" = "$want" ] || { echo "gd: checksum de $name nao confere"; return 1; }
}

cmd_setup() {
  local templates=0 python=0 arch name dest="$GAMES_HOME/godot/$VERSION"
  for a in "$@"; do
    case "$a" in --templates) templates=1 ;; --python) python=1 ;; *) die "setup: opcao desconhecida: $a" ;; esac
  done
  if ! godot_bin > /dev/null; then
    case "$(uname -s)-$(uname -m)" in
      Linux-x86_64) arch=linux.x86_64 ;;
      Linux-aarch64) arch=linux.arm64 ;;
      *) echo "gd: instale o Godot $VERSION a mao e exporte GODOT=<binario>"; return 1 ;;
    esac
    name="Godot_v${VERSION}_$arch.zip"
    echo "baixando $name"
    fetch "$RELEASES/$VERSION/$name" "$TMP/$name" && check_sha "$TMP/$name" "$name" || return 1
    mkdir -p "$dest" "$TMP/zip"
    unzip -oq "$TMP/$name" -d "$TMP/zip" && mv "$TMP/zip/${name%.zip}" "$dest/godot" && chmod +x "$dest/godot" || return 1
  fi
  echo "Godot: $(godot_bin) ($("$(godot_bin)" --version 2> /dev/null))"
  if ! have_xvfb && command -v apt-get > /dev/null && command -v dpkg > /dev/null; then
    echo "baixando a tela virtual (Xvfb), so para o harness"
    mkdir -p "$TMP/deb" "$GAMES_HOME/xvfb"
    if (cd "$TMP/deb" && apt-get download xvfb xserver-common x11-xkb-utils xkb-data libxfont2 libfontenc1 libxkbfile1 libxcvt0 libunwind8) > "$TMP/deb.log" 2>&1; then
      for a in "$TMP"/deb/*.deb; do dpkg -x "$a" "$GAMES_HOME/xvfb"; done
    fi
    have_xvfb || { rm -rf "$GAMES_HOME/xvfb"; echo "nao deu sem root; rode: sudo apt-get install -y xvfb"; }
  fi
  have_xvfb && echo "tela virtual: Xvfb"
  if [ "$templates" = 1 ] && [ ! -d "$(templates_dir)" ]; then
    name="Godot_v${VERSION}_export_templates.tpz"
    echo "baixando $name (~1,2 GB; so Linux, Windows e Web ficam no disco)"
    fetch "$RELEASES/$VERSION/$name" "$TMP/$name" && check_sha "$TMP/$name" "$name" || return 1
    mkdir -p "$TMP/tpl"
    unzip -oq "$TMP/$name" 'templates/version.txt' 'templates/linux_*x86_64' 'templates/windows_*x86_64*' 'templates/web_nothreads_*' -d "$TMP/tpl" || return 1
    mkdir -p "$(dirname "$(templates_dir)")" && mv "$TMP/tpl/templates" "$(templates_dir)" || return 1
  fi
  [ -d "$(templates_dir)" ] && echo "templates de export: $(templates_dir)"
  if [ "$python" = 1 ] && [ ! -x "$GAMES_HOME/venv/bin/python" ]; then
    python3 -m venv "$GAMES_HOME/venv" && "$GAMES_HOME/venv/bin/pip" install -q numpy pillow || return 1
  fi
  [ -x "$GAMES_HOME/venv/bin/python" ] && echo "python da arte: $GAMES_HOME/venv"
  return 0
}

cmd_doctor() {
  local bad=0 b
  line() { printf '%s %-22s %s\n' "$1" "$2" "$3"; }
  if b="$(godot_bin)"; then line "OK " "godot" "$b $("$b" --version 2> /dev/null)"; else bad=1; line "NO " "godot" "bash scripts/gd.sh setup"; fi
  if [ -f project.godot ]; then line "OK " "project.godot" "$ROOT"; else bad=1; line "NO " "project.godot" "crie com /bc-harness-games:game-setup"; fi
  if have_xvfb; then line "OK " "tela dos gates" "Xvfb (virtual, invisivel)"
  elif [ -n "${DISPLAY:-}" ]; then line "-- " "tela dos gates" "DISPLAY=$DISPLAY: funciona, mas fica muito lento com a tela do Windows apagada. Rode: bash scripts/gd.sh setup"
  else line "-- " "tela dos gates" "sem tela: gates sem imagem. Rode: bash scripts/gd.sh setup"; fi
  if [ -d "$(templates_dir)" ]; then line "OK " "templates de export" "$(templates_dir)"; else line "-- " "templates de export" "bash scripts/gd.sh setup --templates"; fi
  if [ -x "$GAMES_HOME/venv/bin/python" ]; then line "OK " "python da arte" "$GAMES_HOME/venv"; else line "-- " "python da arte" "bash scripts/gd.sh setup --python"; fi
  for b in claude git; do command -v $b > /dev/null 2>&1 && line "OK " "$b" "$(command -v $b)" || { bad=1; line "NO " "$b" "nao encontrado"; }; done
  git lfs version > /dev/null 2>&1 && line "OK " "git lfs" "" || line "-- " "git lfs" "recomendado: os assets binarios vao por LFS"
  return "$bad"
}

cmd="${1:-}"; [ $# -gt 0 ] && shift
case "$cmd" in
  setup) cmd_setup "$@" ;;
  doctor) cmd_doctor ;;
  import) need_godot; do_import; grep -E 'ERROR' .phases/import.log 2> /dev/null | head -20; true ;;
  test) cmd_test "$@" ;;
  feel) cmd_feel "$@" ;;
  shots) cmd_shots "$@" ;;
  shot)
    [ $# -ge 1 ] || die "shot CENA [CAMERA] [SEGUNDOS]"
    printf 'shot\t%s\t%s\t%s\n' "$1" "${2:-main}" "${3:-0.5}" > "$TMP/one.tsv"
    cmd_shots --list "$TMP/one.tsv" && echo ".phases/shots/shot.png" ;;
  soak) cmd_soak "$@" ;;
  assets) cmd_assets "$@" ;;
  export) cmd_export "$@" ;;
  play) need_godot; do_import; gpu_env; "$G" "$@" ;;
  run) need_godot; [ "${1:-}" = "--" ] && shift; "$G" "$@" ;;
  sig) tree_sig ;;
  *) sed -n '3,40p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
