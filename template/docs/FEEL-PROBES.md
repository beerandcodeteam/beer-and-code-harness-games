# Probes de feel

Uma probe joga uma cena com input roteirizado, grava cada quadro e mede o que o jogador sentiria. Fica em `.spec/init/game-feel.md`, seção `## Probes`, num bloco ```json embaixo de `### FP-n: título`.

```bash
bash scripts/gd.sh feel                # todas
bash scripts/gd.sh feel FP-1 FP-4      # algumas
```

Saída em `.phases/feel/`: `FP-n.png` (tira de quadros da cena), `FP-n.zoom.png` (o personagem de perto), `FP-n.csv` (amostras) e `FP-n.tsv` (medida, valor, limite, veredito).

## Campos

| Campo | Significa |
|---|---|
| `scene` | cena aberta como cena corrente |
| `subject` | quem é medido: caminho a partir da raiz da cena, `group:nome` ou `/root/...` |
| `visual` | filho com a arte (default `Visual`): é nele que se procura pose parada |
| `plane` | eixos da velocidade: `x`, `xy` (default 2D), `xz` (default 3D) |
| `warmup`, `seconds` | espera antes do tempo 0 (default 0.5) e duração (default 3) |
| `input` | lista de eventos, tempo `t` em segundos: `{"t":0.5,"tap":"jump"}`, `{"t":0.5,"hold":"move_right","for":1.5,"strength":1}`, `{"t":1,"press":"aim"}`, `{"t":2,"release":"aim"}`, `{"t":1,"mouse":[200,0],"for":0.5}` |
| `driver` | script com `tick(tree, t)` chamado a cada passo, para o que o input não alcança |
| `checks` | medidas com `min`, `max` ou `eq`; `from` e `to` recortam o tempo |
| `floors` | muda ou desliga um piso: `{"pose_frozen_moving": false}` |
| `shots` | instantes das imagens (default: 12 espalhados) · `zoom`: fração da altura no recorte (default 0.4) |

Em 2D o eixo y é medido para cima, como em 3D.

## Medidas

| Medida | O que é |
|---|---|
| `response_ms` | do `from` (o instante do input) até a velocidade começar a mudar. O melhor possível é 17 (um quadro); com `is_action_just_pressed` em `_physics_process`, 34 |
| `time_to_speed` | segundos até 95% de `target` |
| `stop_time` | segundos do `from` (soltou o botão) até parar |
| `max_speed`, `mean_speed`, `distance`, `move_x`, `move_y`, `move_z` | no intervalo |
| `jump_height`, `air_time` | `from` no instante do pulo |
| `anim_share` | fração dos quadros com `anim_state` contendo um dos nomes de `any` |
| `anim_response_ms` | até a animação mudar |
| `anim_changes` | quantas trocas houve (piscando entre estados?) |
| `anim_pop_deg` | maior giro de um osso entre dois quadros: tranco |
| `foot_slide` | pé apoiado: 0 gruda no chão, 1 patina (3D com ossos) |
| `pose_frozen`, `pose_frozen_moving` | fração do tempo com a pose parada; idem, só enquanto anda |
| `screen_x`, `screen_y` | posição média na tela, 0 a 1 |
| `subject_visible` | fração dos quadros dentro da tela |
| `camera_jitter` | fração dos quadros em que o personagem treme na tela |
| `camera_settle` | segundos até ele parar na tela |
| `camera_max_step` | maior salto da câmera entre dois quadros |
| `camera_occluded` | fração dos quadros com parede entre câmera e personagem (3D) |
| `property` | valor de `property` no nó `node` (default: o `subject`), com `when`: `end`, `any`, `all`, `never` |

Pisos que toda probe com `subject` ganha: `subject_visible` ≥ 0.9, `camera_jitter` ≤ 0.08, `pose_frozen_moving` ≤ 0.35 e nenhum erro de script.

A pose é lida dos nós dentro de `Visual`: posição, rotação e escala, quadro de sprite, ossos, pontos de `Polygon2D` e `Line2D`. Arte desenhada em `_draw()` ou animada só por shader não aparece aí e reprova `pose_frozen_moving`: monte o personagem com nós que se movem.

A animação é lida de `anim_state`; sem ela, do AnimationTree, do AnimatedSprite2D ou do AnimationPlayer.
