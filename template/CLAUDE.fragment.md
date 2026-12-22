<!-- bc-harness-games:start -->
## Fluxo de jogo (bc-harness-games)

- `/bc-harness-games:game-init`: a única conversa. Vira `.spec/init/game-brief.md` e solta o piloto automático.
- `bash scripts/autopilot.sh` (`--detach`, `status`): spec, arte, fases, polimento e executáveis, sem ninguém no meio. Interrompeu? O mesmo comando continua.
- Jogou e quer mudar: `bash scripts/autopilot.sh tune "o que sentiu"`.
- Enquanto o piloto roda, não mexa no projeto: ele commita tudo o que encontra.

### Convenções

- Godot só por `bash scripts/gd.sh` (`test`, `feel`, `shot`, `soak`, `play`, `export`). Testes: `docs/TESTS.md`. Medidas de controle, câmera e animação: `docs/FEEL-PROBES.md`. Arte: `docs/ART-PIPELINE.md`.
- GDScript tipado. Regras em classes puras; números de tuning em Resources de `data/`; corpo de gameplay com a arte num filho `Visual`; estado exposto em `anim_state`.
- Não edite `addons/harness/`, `scripts/`, `assets/` (gerado) nem `ArtSource/status.tsv`.
- Nunca gere arte sem cotar e ter o OK: gasta créditos. O teto é o `**Art budget:**` do brief.
- Aqui não se usa `/bc-harness:init` (é para apps web).
<!-- bc-harness-games:end -->
