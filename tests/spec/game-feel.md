# Fixture — Game Feel

## Overview

Snappy.

## Input Actions

| Action | Keyboard | Gamepad | Does |
|---|---|---|---|
| `move_left` | A | stick | runs left |
| `move_right` | D | stick | runs right |
| `jump` | Space | A | jumps |

## Movement & Actions

| Parameter | Value | Why |
|---|---|---|
| Top speed | 220 px/s | crosses the screen in 3 s |

## Camera

Follows the player with smoothing 8.

## Animation Table

| Subject | State | Clip | Source | Notes |
|---|---|---|---|---|
| Hero | idle | `idle` | clip | loop |
| Hero | run | `run` | clip | speed_scale follows speed |
| Hero | walk | `walk` | clip (ART-2) | loop |
| Hero | jump | `jump` | clip | once |
| Hero | hurt | `hurt` | clip | once |
| Hero | land | squash | code | 0.1 s |

## Juice

- Landing: squash 0.8 for 0.1 s.

## Probes

### FP-1: Run answers at once

```json
{
 "scene": "res://scenes/good_2d.tscn",
 "subject": "Player",
 "plane": "x",
 "seconds": 3,
 "input": [
  {
   "t": 0.5,
   "hold": "move_right",
   "for": 1.5
  }
 ],
 "checks": [
  {
   "metric": "response_ms",
   "from": 0.5,
   "to": 1,
   "max": 50
  },
  {
   "metric": "time_to_speed",
   "target": 220,
   "from": 0.5,
   "to": 2,
   "max": 0.15
  },
  {
   "metric": "stop_time",
   "from": 2,
   "max": 0.15
  },
  {
   "metric": "move_x",
   "from": 0.5,
   "to": 2,
   "min": 200
  },
  {
   "metric": "anim_share",
   "any": [
    "run"
   ],
   "from": 0.7,
   "to": 1.9,
   "min": 0.95
  },
  {
   "metric": "screen_x",
   "from": 1.5,
   "to": 2,
   "min": 0.4,
   "max": 0.65
  }
 ]
}
```

### FP-2: Jump arc

```json
{
 "scene": "res://scenes/good_2d.tscn",
 "subject": "group:player",
 "plane": "x",
 "seconds": 2,
 "input": [
  {
   "t": 0.5,
   "tap": "jump"
  }
 ],
 "checks": [
  {
   "metric": "jump_height",
   "from": 0.5,
   "min": 60,
   "max": 90
  },
  {
   "metric": "air_time",
   "from": 0.5,
   "min": 0.5,
   "max": 0.9
  },
  {
   "metric": "anim_share",
   "any": [
    "jump"
   ],
   "from": 0.55,
   "to": 0.9,
   "min": 1
  },
  {
   "metric": "property",
   "property": "velocity:x",
   "eq": 0,
   "when": "all"
  }
 ]
}
```

### FP-3: Camera keeps the hero framed

```json
{
 "scene": "res://scenes/good_2d.tscn",
 "subject": "Player",
 "plane": "x",
 "seconds": 3,
 "input": [
  {
   "t": 0.5,
   "hold": "move_right",
   "for": 1.5
  }
 ],
 "checks": [
  {
   "metric": "screen_x",
   "from": 1.5,
   "to": 2,
   "min": 0.4,
   "max": 0.65
  }
 ]
}
```

### FP-4: Jump animation starts with the jump

```json
{
 "scene": "res://scenes/good_2d.tscn",
 "subject": "group:player",
 "plane": "x",
 "seconds": 2,
 "input": [
  {
   "t": 0.5,
   "tap": "jump"
  }
 ],
 "checks": [
  {
   "metric": "anim_response_ms",
   "from": 0.5,
   "max": 50
  }
 ]
}
```
