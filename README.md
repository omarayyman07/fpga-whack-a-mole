# FPGA Whack-a-Mole

An arcade Whack-a-Mole game built entirely in VHDL on a Terasic DE10-Lite (Intel MAX 10 FPGA), with IR sensors and a servo-driven bonus mole.

<img width="450" alt="Hardware prototype" src="https://github.com/user-attachments/assets/035946d5-ca46-40c4-8b58-c6abf4624284" />

*The prototype: DE10-Lite board, breadboard, 4 IR sensors and the golden-mole servo.*


## How it plays
- **Holes 1–3:** LED moles. A lit LED means a mole is up.
- **Hole 4:** the golden mole, raised by an MG996R servo (+5 bonus).
- **Hits** are detected by KY-032 infrared sensors.
- **Scoring:** +1 normal hit, +3 quick hit (< 0.7 s), +5 golden mole, −1 empty hole.
- **Modes:** EASY, HARD, RUSH (speeds up as time runs out); 60 s rounds; high score kept across games.

## Controls
| Control | Function |
|---|---|
| SW0 | ON / OFF |
| SW1 / SW2 | HARD / RUSH mode |
| SW3 | IR sensors (up) or test switches SW6–SW9 (down) |
| KEY0 | Start |
| KEY1 | Reset score (high score kept) |
| HEX5–4 / HEX3–2 / HEX1–0 | Time / score / high score |

## Design
| Module | Purpose |
|---|---|
| `whack_a_mole.vhd` | Top level: OFF / READY / PLAYING / GAME OVER state machine, scoring, timer, high score, LFSR mole selection |
| `servo_pwm.vhd` | 50 Hz servo PWM with soft start and a 0.4 s ramp |
| `sound_player.vhd` | Beep patterns on an active buzzer |
| `debouncer.vhd` | 2-flip-flop synchroniser + 10 ms debounce |
| `seg7_decoder.vhd` | 7-segment display driver |
| `whack_pkg.vhd` | Shared constants |

### State machine

```mermaid
stateDiagram-v2
    direction LR
    [*] --> OFF
    OFF --> READY : SW0 up
    READY --> PLAYING : KEY0 (start)
    READY --> READY : KEY1 (score = 0)
    PLAYING --> PLAYING : KEY1 (score = 0, round restarts)
    PLAYING --> GAME_OVER : timer = 0
    GAME_OVER --> PLAYING : KEY0 (new game, high score kept)
    GAME_OVER --> READY : KEY1 (score = 0)
    READY --> OFF : SW0 down
    PLAYING --> OFF : SW0 down
    GAME_OVER --> OFF : SW0 down

    note right of GAME_OVER
        High score updated here,
        only if the score is higher
    end note
```

## Build
1. Open `whack_a_mole.qpf` in Quartus Prime Lite (device 10M50DAF484C7G).
2. Compile and program the board.

## Simulation
In ModelSim / Questa, change directory to `sim/` and run `do run_sim.do`. The self-checking testbench runs 11 checks and ends with `ALL TESTS PASSED`.

<img width="1898" height="1004" alt="waveform_game" src="https://github.com/user-attachments/assets/305f09ed-52d3-4ebd-80f2-951b4234562e" />

*Gameplay: moles popping up, hits detected, and the score increasing.*

<img width="1891" height="1008" alt="waveform_game_over" src="https://github.com/user-attachments/assets/3367ef93-55a3-492f-b498-579fdee010f9" />

*Game over: the timer reaches 0 and the high score is updated.*


## Hardware
Pin numbers refer to the DE10-Lite's 2×20 GPIO header (JP1).
- KY-032 IR sensors on header pins 5–8, powered from 3.3 V
- MG996R servo signal on header pin 1, powered by a separate 5 V supply with a shared ground
- Active buzzer via a BC547 transistor on header pin 9
- Mole LEDs (with 270 Ω resistors) on header pins 13–16

## Team
Digital System Design course project, GUC, Winter 2026.
Built by: Omar Elkhodary, Mohamed Wessam, Ibrahim Elsaid, Karim Bahey, and Farouk Zaki
