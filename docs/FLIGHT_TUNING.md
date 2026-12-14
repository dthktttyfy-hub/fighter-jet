# Flight tuning (issue #20)

The owner flew the Web 1 build: the bank was too subtle, the response slightly slow and the
Nighthawk blended into the sky. These are the values that changed. Nothing else about flight did.

| Setting | Where | Before | After |
|---|---|---|---|
| Full bank (`MAX_BANK`) | `scripts/player.gd` | 0.45 rad (26°) | **0.70 rad (40°)** |
| Bank response (`BANK_RESPONSE`) | `scripts/player.gd` | 8 | **10** (roll catches up in about 0.1 s instead of 0.125 s) |
| Time to top speed (`ACCEL`) | `scripts/player.gd` | 0.06 s | **0.05 s** |
| Sky colour | `scenes/main.tscn` | `#131f36` dark navy | **`#6194d1` daylight blue** |
| Far clouds | `scenes/main.tscn` | dark blue, 75 % | pale blue `(0.60, 0.74, 0.92)`, 70 % |
| Near clouds | `scenes/main.tscn` | mid blue, 60 % | near-white `(0.86, 0.92, 1.0)`, 60 % |
| Web page margin and theme colour | `web/shell.html` | `#131f36` | **`#6194d1`**, the sky colour |

**Kept as they were:** top speed 9 units/s, travel bounds `Playfield.PLAYER_BOUNDS`, the touch
stick layout, and the safe-area handling. The jet is dark and the sky is now light, and clouds are
lighter than the sky, so the silhouette stays the darkest shape on screen.

## Before and after

Pictures at game scale (720 × 1280, shown in a 450 × 800 window), taken after holding left or
right for 0.4 s so the jet is mid-turn. Command:
`"$GODOT" --path . --resolution 450x800 -- --shot=out.png --hold=move_left`.

![Before and after: left, level, right](art/flight-tuning-20.png)

Left to right: before (left, level, right), then after (left, level, right).

## Tests

- `bash tools/check.sh`: the banking check now expects a wing drop between 0.55 and
  `sin(MAX_BANK)` for both left and right (symmetry), and a return to level within 1 s.
- The bounds, speed and touch checks are unchanged and still pass.
- `--hold` in `scripts/screenshot.gd` is a debug-only picture option.
