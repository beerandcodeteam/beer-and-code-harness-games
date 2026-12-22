# Beer and Code Harness — Games (`bc-harness-games`)

Plugin de [Claude Code](https://claude.com/claude-code) que faz jogos em Godot: você descreve o jogo uma vez, e o piloto automático especifica, desenha, anima, programa, mede, refina e exporta. Você volta para jogar.

## Usar

```
/plugin marketplace add beerandcodeteam/beer-and-code-harness-games
/plugin install bc-harness-games@beer-and-code-games
```

Numa pasta vazia, **dentro do WSL** (`~/projects/meu-jogo`, não `/mnt/c`):

```
/bc-harness-games:game-init um roguelike de cozinha, visto de cima, em que...
```

Ele instala o que falta, faz as perguntas que só você responde (sensação, referências, 2D ou 3D, câmera, visual, tamanho, teto de créditos), mostra o resumo e pede **um** OK. Depois:

```bash
bash scripts/autopilot.sh status              # onde está
tail -f .autopilot/run.log                    # ao vivo
bash scripts/autopilot.sh                     # retoma, se algo interrompeu
bash scripts/gd.sh play                       # joga
bash scripts/autopilot.sh tune "o pulo está flutuante e a câmera atrasa"
```

No fim, `RELATORIO.md` diz o que ficou pronto, o que ficou para trás, quanto custou, e os executáveis estão em `build/`.

## O que acontece sem você

```
game-brief.md  (você)
   │
   ├─ spec      conceito → stories → feel → arte → técnica → fases     uma sessão por documento, com checagem mecânica
   ├─ arte      gera em paralelo; um revisor olha cada imagem e folha de quadros; nunca passa do teto
   ├─ build     ralph: uma sessão por fase, um commit por fase
   │              gate 2  testes + feel + screenshots, tudo junto, em segundos
   │              gate 3  verificador independente lê o código e olha as imagens
   ├─ polish    um crítico olha o jogo inteiro, dá nota e escreve a próxima rodada; repete até liberar
   └─ ship      suite completa, executáveis, relatório
```

- **Feel é especificado e medido.** `game-feel.md` fixa controle, câmera e uma animação por ação, em números. As *probes* jogam o jogo com input roteirizado e reprovam resposta lenta, pé patinando, pose parada, câmera tremendo ou tapada.
- **Personagem primeiro.** Controle, câmera e animação do herói são a fase 2, com o dobro de tentativas. Conteúdo só depois.
- **Nada do visual vem pronto.** 2D ou 3D, estilo, paleta e composição de tela são decididos por jogo.
- **Falha não vira espera.** Limite de uso: aguarda o reset. Higgsfield fora do ar: tenta de novo e, em último caso, desenha em código. Fase que não fecha: segue, e o crítico a pega depois.

O que ele não faz: ouvir áudio, e dizer se é *divertido*. Isso é você, no `tune`.

## Requisitos

Linux ou WSL2 (Ubuntu), Git, Python 3.9+, Claude Code. O resto o `game-setup` baixa para `~/.local/share`, sem root: Godot (versão em `template/scripts/godot.version`), templates de export, tela virtual (Xvfb) e numpy/pillow. Para arte por IA: [Higgsfield CLI](https://www.npmjs.com/package/@higgsfield/cli) 1.2.5+ com login e créditos.

As sessões do piloto rodam com `--dangerously-skip-permissions`: sem ninguém para aprovar comandos, elas podem executar tudo o que o seu usuário pode. Se essa máquina tem chaves de produção, rode o piloto em outro usuário ou outra distro WSL.

No WSL, deixe um terminal aberto e o computador acordado enquanto o piloto roda.

## Onde está cada coisa

| Pasta | O quê |
|---|---|
| `skills/` | a conversa (`game-init`), um passo de spec por skill, revisão de arte (`game-art`), crítico (`game-polish`) |
| `scripts/install.sh` | instala ou atualiza as peças no projeto do jogo |
| `template/scripts/` | `autopilot.sh`, `ralph.sh`, `gd.sh` (porta única para o Godot), `spec_check.py`, `art/hfart.py` |
| `template/addons/harness/` | testes, probes, screenshots, soak e montagem de animações, dentro do Godot |
| `template/docs/` | referência de testes, probes e arte, que vai para o projeto |
| `tests/` | `bash tests/run.sh`: tudo, com Godot de verdade e IA simulada |

## Origem do código

`template/scripts/ralph.sh` e `ralph-watch.sh` vêm do [bc-harness](https://github.com/beerandcodeteam/beer-and-code-harness) 0.3.2.

O script de texturas, `template/scripts/art/vendor/pipeline.py`, é da [Higgsfield AI](https://github.com/higgsfield-ai/skills) (skill `higgsfield-websites`), sem alterações, sob licença MIT: o aviso está em `template/scripts/art/vendor/LICENSE`.

Todo o resto: licença MIT (ver `LICENSE`).
