# Arte por IA

`scripts/art/hfart.py` lê os assets `ART-n` de `.spec/init/art-direction.md`, gera no Higgsfield e entrega pronto para o Godot em `assets/`.

| Tipo | Como é feito | Entrega |
|---|---|---|
| Personagem 2D | concept → um spritesheet por clip (`autosprite`) | `SpriteFrames` (.tres), um nome por clip |
| Personagem 3D | concept → modelo com esqueleto (`image_to_3d`) → clips da biblioteca (`meshy_multi_animation`) | cena (.tscn) com `AnimationPlayer` |
| Prop, cenário 3D | concept → modelo | `.glb` |
| Sprite, UI | imagem em fundo magenta, recortada | `.png` transparente |
| Textura | imagem → emenda corrigida e mapas PBR | `x_basecolor/_normal/_roughness/_height.png` |
| Som | `seed_audio`, `elevenlabs_music_v2_5` | `.wav`, `.ogg` ou `.mp3` |

Na montagem, os clips 3D perdem o deslocamento da raiz (quem move é o código) e a escala é normalizada.

## Dinheiro

- O teto é o `**Art budget:**` do `game-brief.md`. Cada etapa é cotada e reservada em `ArtSource/ledger.tsv` **antes** de gerar; o que passaria do teto não é pedido.
- Pedido recusado pelo serviço volta para o saldo. Job que falhou depois de criado continua contado, por segurança.
- Sem `--yes`, `gen` e `batch` só cotam.

## Estados

`pending → concept-review → concept-ok → review → approved` (personagens, props, cenário) ou `pending → review → approved` (o resto). Três tentativas por asset. O que não fica pronto vira `procedural`: o código desenha, conforme o `**Placeholder:**`.

No piloto automático um revisor de IA olha cada imagem e folha de quadros, aprova ou devolve com nota. Áudio ele não ouve: confira você no fim.

## Comandos úteis

```bash
python3 scripts/art/hfart.py list
python3 scripts/art/hfart.py catalog run        # animações 3D disponíveis (grátis)
python3 scripts/art/hfart.py gen ART-3          # cota (grátis)
python3 scripts/art/hfart.py reject ART-3 --clip hurt --note "less blur"
python3 scripts/art/hfart.py remap ART-3 walk=Run_02     # clip com nome trocado (grátis)
python3 scripts/art/hfart.py build              # remonta SpriteFrames e cenas (grátis)
```
