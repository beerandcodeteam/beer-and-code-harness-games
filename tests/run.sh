#!/usr/bin/env bash
# Todos os testes do harness. Usa Godot de verdade; claude e higgsfield sao falsos (nada e gasto).
cd "$(dirname "$0")" || exit 1
red=0
for t in test-install test-spec test-gates test-art test-ralph test-autopilot; do
  echo; echo "### $t"; bash "$t.sh" || red=1
done
exit $red
