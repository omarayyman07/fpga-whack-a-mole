-- =====================================================================
-- tb_whack_a_mole.vhd  -  ModelSim / Questa testbench
--
-- Runs the real design FAST: CLKS_PER_US = 1, so 1 game-millisecond is
-- 1000 clocks (20 us of simulated time) and the game lasts 8 s.
--
-- What it checks (project requirements in brackets):
--   T1  ON -> READY shows time 08, score 00, high 00          [1, 15, 18]
--   T2  START begins a game, a "player" whacks moles, score rises  [2, 7, 9, 12]
--   T3  whacking an EMPTY hole costs 1 point                   [12]
--   T4  RESET SCORE restarts the game with score 00            [3]
--   T5  timer runs out -> GAME OVER, high score = final score  [5, 6, 11, 16]
--   T6  RESET after game over keeps the high score             [4]
--   T7  a worse game (HARD mode, no whacks) does NOT change it [6, 8, 17]
--   T8  OFF blanks the displays, ON again still has high score [1, 5]
-- Results are printed in the transcript; the last line says PASSED/FAILED.
-- =====================================================================
library ieee;
use ieee.std_logic_1164.all;

entity tb_whack_a_mole is
end entity;

architecture sim of tb_whack_a_mole is

  constant GAME_S : integer := 8;
  constant N_M    : integer := 4;                   -- holes: 1..3 LED moles, 4 = golden (servo) mole
  constant CLK_T  : time    := 20 ns;               -- 50 MHz
  constant MS     : time    := 1000 * CLK_T;        -- one game-millisecond (CLKS_PER_US = 1)

  signal clk      : std_logic := '0';
  signal done     : boolean   := false;

  signal key      : std_logic_vector(1 downto 0) := "11";
  signal ctrl_sw  : std_logic_vector(5 downto 0) := (others => '0');   -- SW5..SW0
  signal hit_sw   : std_logic_vector(3 downto 0) := (others => '0');   -- SW9..SW6 (player)
  signal extra_sw : std_logic_vector(3 downto 0) := (others => '0');   -- SW9..SW6 (test T3)
  signal sw       : std_logic_vector(9 downto 0);
  signal ir       : std_logic_vector(3 downto 0) := (others => '1');   -- sensors idle (HIGH)

  signal ledr     : std_logic_vector(9 downto 0);
  signal hex0, hex1, hex2, hex3, hex4, hex5 : std_logic_vector(7 downto 0);
  signal buzzer   : std_logic;
  signal mole_led : std_logic_vector(3 downto 0);
  signal servo    : std_logic_vector(3 downto 0);

  signal whack_en : boolean := false;               -- the simulated player is active

  -- decode one 7-segment digit back to a number (-1 = blank/unknown)
  function seg_val (s : std_logic_vector(7 downto 0)) return integer is
  begin
    case s(6 downto 0) is
      when "1000000" => return 0;
      when "1111001" => return 1;
      when "0100100" => return 2;
      when "0110000" => return 3;
      when "0011001" => return 4;
      when "0010010" => return 5;
      when "0000010" => return 6;
      when "1111000" => return 7;
      when "0000000" => return 8;
      when "0010000" => return 9;
      when others    => return -1;
    end case;
  end function;

begin

  clk <= not clk after CLK_T / 2 when not done else '0';
  sw  <= (hit_sw xor extra_sw) & ctrl_sw;

  dut : entity work.whack_a_mole
    generic map (CLKS_PER_US => 1, GAME_SECONDS => GAME_S, N_MOLES => N_M)
    port map (
      CLOCK_50 => clk,  KEY => key,  SW => sw,  LEDR => ledr,
      HEX0 => hex0, HEX1 => hex1, HEX2 => hex2, HEX3 => hex3, HEX4 => hex4, HEX5 => hex5,
      BUZZER => buzzer, MOLE_LED => mole_led, SERVO => servo, IR => ir);

  -- -----------------------------------------------------------------
  -- Simulated player: one process per hole. When a mole pops up it
  -- waits a reaction time, then flips that hole's switch (= a whack).
  -- Holes 1,2 react in 100 ms (quick, +3); holes 3,4 in 600 ms (+1).
  -- -----------------------------------------------------------------
  gen_player : for i in 0 to 3 generate
    process
    begin
      wait until mole_led(i) = '1';
      if whack_en then
        if i < 2 then
          wait for 100 * MS;
        else
          wait for 600 * MS;
        end if;
        if whack_en then
          hit_sw(i) <= not hit_sw(i);
        end if;
      end if;
      wait for 30 * MS;
    end process;
  end generate;

  -- -----------------------------------------------------------------
  -- Main test sequence
  -- -----------------------------------------------------------------
  stim : process
    variable errors : integer := 0;
    variable s_before, s_after, high1 : integer;
    variable seen   : std_logic_vector(3 downto 0);
    variable empty  : integer;

    impure function time_v  return integer is begin return seg_val(hex5) * 10 + seg_val(hex4); end;
    impure function score_v return integer is begin return seg_val(hex3) * 10 + seg_val(hex2); end;
    impure function high_v  return integer is begin return seg_val(hex1) * 10 + seg_val(hex0); end;

    procedure check (cond : boolean; msg : string) is
    begin
      if cond then
        report "PASS: " & msg;
      else
        report "FAIL: " & msg severity error;
        errors := errors + 1;
      end if;
    end procedure;

    procedure press (n : integer) is
    begin
      key(n) <= '0';
      wait for 30 * MS;
      key(n) <= '1';
      wait for 20 * MS;
    end procedure;

  begin
    wait for 5 * MS;

    -- T1: switch ON -------------------------------------------------
    ctrl_sw(0) <= '1';                         -- SW0 ON, EASY mode, switch input
    wait for 20 * MS;
    check(time_v = GAME_S and score_v = 0 and high_v = 0,
          "T1 READY shows time " & integer'image(time_v) & ", score 0, high 0");

    -- T2: START and play ---------------------------------------------
    whack_en <= true;
    press(0);
    wait for 3000 * MS;
    check(score_v > 0, "T2 player scored " & integer'image(score_v) & " points in 3 s");

    -- T3: whack an empty hole ---------------------------------------
    whack_en <= false;
    wait for 700 * MS;                         -- let the player's pending whacks finish
    seen := "0000";
    for t in 1 to 15 loop                      -- watch 150 ms to find a hole with no mole
      seen := seen or mole_led;
      wait for 10 * MS;
    end loop;
    empty := 0;
    for i in N_M - 1 downto 0 loop             -- only holes that are in use
      if seen(i) = '0' then empty := i; end if;
    end loop;
    s_before := score_v;
    extra_sw(empty) <= not extra_sw(empty);
    wait for 50 * MS;
    s_after := score_v;
    if s_before > 0 then
      check(s_after = s_before - 1, "T3 empty-hole whack: score " &
            integer'image(s_before) & " -> " & integer'image(s_after));
    else
      check(s_after = 0, "T3 empty-hole whack at score 0 stays 0");
    end if;

    -- T4: RESET SCORE during the game --------------------------------
    whack_en <= true;
    wait for 1500 * MS;
    press(1);
    check(score_v = 0 and time_v = GAME_S, "T4 RESET SCORE: score 0, timer restarted");

    -- T5: play the full game until GAME OVER --------------------------
    wait for (GAME_S * 1000 + 300) * MS;
    high1 := high_v;
    check(time_v = 0, "T5 timer reached 00 (GAME OVER)");
    check(high1 = score_v and high1 > 0,
          "T5 high score = final score = " & integer'image(high1));

    -- T6: RESET after game over keeps the high score -----------------
    press(1);
    check(score_v = 0 and high_v = high1, "T6 RESET keeps high score " & integer'image(high_v));

    -- T7: worse game in HARD mode does not change the high score -----
    whack_en    <= false;
    ctrl_sw(1)  <= '1';                        -- HARD mode
    wait for 10 * MS;
    press(0);
    wait for (GAME_S * 1000 + 300) * MS;
    check(time_v = 0 and score_v = 0, "T7 HARD game over with score 0");
    check(high_v = high1, "T7 high score unchanged (" & integer'image(high_v) & ")");

    -- T8: OFF then ON ------------------------------------------------
    ctrl_sw(0) <= '0';
    wait for 20 * MS;
    check(hex0 = "11111111" and hex5 = "11111111", "T8 OFF blanks the displays");
    ctrl_sw(0) <= '1';
    wait for 20 * MS;
    check(high_v = high1, "T8 back ON, high score still " & integer'image(high_v));

    -- Summary ----------------------------------------------------------
    if errors = 0 then
      report "=========== ALL TESTS PASSED ===========";
    else
      report "=========== " & integer'image(errors) & " TEST(S) FAILED ===========" severity error;
    end if;
    done <= true;
    wait;
  end process;

end architecture;
