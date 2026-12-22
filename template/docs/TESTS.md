# Testes

| Pasta | O que vai | Custo | Quando roda |
|---|---|---|---|
| `tests/unit/` | regra pura, sem cena | milissegundos | toda fase |
| `tests/sim/` | cena e física com tempo simulado | dezenas de ms | toda fase |
| `tests/e2e/` | um bot joga um fluxo inteiro | segundos | marcos e fim |
| `tests/feel/` | cenas das probes (não são testes) | segundos | fases com `**Feel check:**` |

```bash
bash scripts/gd.sh test                        # unit + sim, em paralelo
bash scripts/gd.sh test tests/sim/test_x.gd    # um arquivo
bash scripts/gd.sh test --tier all             # com e2e
```

Por que é rápido: o tempo é simulado (10 s de jogo passam em milissegundos), os arquivos são divididos entre processos e uma árvore que já passou não roda de novo.

```gdscript
extends GameTest


func test_buffered_jump() -> void:
	var level := add_scene("res://tests/feel/run.tscn")
	var player: Player = level.get_node("Player")
	check(await until(func() -> bool: return player.is_on_floor(), 2.0), "lands")
	await tap("jump")
	check(player.velocity.y < 0.0, "jumps")
```

- Verificações: `check`, `check_eq`, `check_ne`, `check_near`, `check_between`, `fail`.
- Cena: `add_scene` (some no fim do teste), `open_scene` (vira a cena corrente).
- Tempo: `frames`, `seconds`, `until`. Input: `press`, `release`, `tap`, `hold`, `click`. Quase todos pedem `await`.
- Erro de script reprova o teste. Se o erro é o esperado: `expect_error("trecho")`.
- Não use `OS.delay_msec`, `Time.get_ticks_msec` nem `Timer` de relógio de parede: não andam com o tempo simulado.
- Cada processo tem seu próprio `user://`: testes de save não se atropelam.
- Sorteio: passe um `RandomNumberGenerator` com semente.
