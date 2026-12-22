# Fixture — Game Feel

## Probes

### FP-1: 2D run, good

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

### FP-2: 2D run, bad

```json
{
  "scene": "res://scenes/bad_2d.tscn",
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

### FP-3: 2D jump, good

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

### FP-4: 3D run, good

```json
{
  "scene": "res://scenes/good_3d.tscn",
  "subject": "Player",
  "seconds": 3,
  "input": [
    {
      "t": 0.5,
      "hold": "move_up",
      "for": 2
    }
  ],
  "checks": [
    {
      "metric": "max_speed",
      "min": 3.9,
      "max": 4.1
    },
    {
      "metric": "move_z",
      "from": 0.5,
      "to": 2.5,
      "max": -6
    },
    {
      "metric": "foot_slide",
      "from": 1,
      "to": 2.4,
      "max": 0.3
    },
    {
      "metric": "camera_occluded",
      "max": 0
    },
    {
      "metric": "camera_settle",
      "from": 2.6,
      "max": 0.6
    }
  ]
}
```

### FP-5: 3D run, bad

```json
{
  "scene": "res://scenes/bad_3d.tscn",
  "subject": "Player",
  "seconds": 3,
  "input": [
    {
      "t": 0.5,
      "hold": "move_up",
      "for": 2
    }
  ],
  "checks": [
    {
      "metric": "foot_slide",
      "from": 1,
      "to": 2.4,
      "max": 0.3
    },
    {
      "metric": "camera_occluded",
      "max": 0
    }
  ]
}
```

### FP-6: missing scene

```json
{
  "scene": "res://scenes/none.tscn",
  "seconds": 1
}
```

