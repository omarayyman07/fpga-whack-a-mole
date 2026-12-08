# =====================================================================
# run_sim.do - ModelSim / Questa script for the Whack-a-Mole testbench
# In ModelSim: File > Change Directory (to this sim folder), then type:
#     do run_sim.do
# =====================================================================
vlib work
vcom -93 ../whack_pkg.vhd
vcom -93 ../seg7_decoder.vhd
vcom -93 ../debouncer.vhd
vcom -93 ../servo_pwm.vhd
vcom -93 ../sound_player.vhd
vcom -93 ../whack_a_mole.vhd
vcom -93 tb_whack_a_mole.vhd

vsim -t ns tb_whack_a_mole

# ---- waveforms for the report / video ----
add wave -divider "INPUTS"
add wave -label KEY_start_reset   /tb_whack_a_mole/key
add wave -label SW0_on            /tb_whack_a_mole/sw(0)
add wave -label SW_hammer_6to9    /tb_whack_a_mole/sw(9:6)
add wave -divider "GAME STATE"
add wave -label state             /tb_whack_a_mole/dut/state
add wave -label mode              /tb_whack_a_mole/dut/mode
add wave -label time_left -radix unsigned /tb_whack_a_mole/dut/time_left
add wave -label score     -radix unsigned /tb_whack_a_mole/dut/score
add wave -label high      -radix unsigned /tb_whack_a_mole/dut/high
add wave -label hit_event         /tb_whack_a_mole/dut/hit_ev
add wave -divider "OUTPUTS"
add wave -label mole_up           /tb_whack_a_mole/dut/mole_up
add wave -label bonus_mole        /tb_whack_a_mole/dut/mole_bonus
add wave -label MOLE_LED          /tb_whack_a_mole/mole_led
add wave -label SERVO_pwm         /tb_whack_a_mole/servo
add wave -label BUZZER            /tb_whack_a_mole/buzzer
add wave -label sound_id          /tb_whack_a_mole/dut/snd_id

run -all
wave zoom full
