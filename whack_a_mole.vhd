-- =====================================================================
-- whack_a_mole.vhd  -  TOP LEVEL  -  Smart Arcade Game: Whack-a-Mole
-- Board : Terasic DE10-Lite (MAX 10 10M50DAF484C7G), 50 MHz clock
--
-- CONTROLS
--   SW0        : ON / OFF
--   SW2..SW1   : game mode (choose before START)
--                  SW2=0 SW1=0 -> EASY : 1 mole at a time, stays up 2.0 s
--                  SW2=0 SW1=1 -> HARD : up to 2 moles, stays up 1.2 s
--                  SW2=1       -> RUSH : up to 2 moles, 1.4 s -> 0.8 s as time runs out
--   SW3        : hit input source  0 = slide switches SW6..SW9 (testing)
--                                  1 = IR sensors on GPIO (real game)
--   SW6..SW9   : test "hammer" for moles 1..4 (flip either way = one whack)
--   KEY0       : START a new game
--   KEY1       : RESET SCORE (current score -> 0, game restarts; high score kept)
--
-- SCORING
--   LED mole, normal hit (slower than 0.7 s) : +1
--   LED mole, quick hit  (faster than 0.7 s) : +3
--   GOLDEN mole (servo pops it up, LED blinks): +5   [special target + special sound]
--   whacking an empty hole                   : -1  (never below 0)
--   (a hole stays empty for at least 0.6 s after its mole goes down,
--    so the golden mole's servo always has time to return)
--
-- DISPLAYS
--   HEX5-HEX4 : time left (s)   HEX3-HEX2 : score   HEX1-HEX0 : high score
--   LEDR0     : system ON       LEDR1..3  : selected mode while READY
--   LEDR9..1  : flash on every successful hit, blink at GAME OVER
--
-- STATES : OFF -> READY -> PLAYING -> GAME OVER -> (START) PLAYING ...
--
-- MOLES  : N_MOLES holes (generic, default 4):
--            holes 1 .. N_MOLES-1 : LED moles  (LED on = mole is up, no motor)
--            hole  N_MOLES        : GOLDEN mole, popped up by ONE servo (header pin 1)
--          Hole i uses IR sensor i (header pins 5..8), mole LED i (pins 13..16)
--          and test switch SW(5+i). One servo runs fine on a 5 V / 2 A adapter.
-- =====================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.whack_pkg.all;

entity whack_a_mole is
  generic (
    CLKS_PER_US  : integer := 50;    -- 50 MHz board clock (testbench uses 1 to run fast)
    GAME_SECONDS : integer := 60;    -- length of one game (max 99)
    N_MOLES      : integer range 2 to 4 := 4;  -- holes in use; the LAST one is the golden mole
    -- golden-mole servo positions (pulse width in us), about 11 us per degree:
    --   DOWN = arm horizontal (0 deg, resting)   UP = arm vertical (90 deg)
    -- If the arm swings DOWN instead of up, swap the two values.
    SERVO_DOWN_US : integer := 1000;
    SERVO_UP_US   : integer := 2000
  );
  port (
    CLOCK_50 : in  std_logic;
    KEY      : in  std_logic_vector(1 downto 0);   -- push buttons, active low
    SW       : in  std_logic_vector(9 downto 0);
    LEDR     : out std_logic_vector(9 downto 0);
    HEX0     : out std_logic_vector(7 downto 0);
    HEX1     : out std_logic_vector(7 downto 0);
    HEX2     : out std_logic_vector(7 downto 0);
    HEX3     : out std_logic_vector(7 downto 0);
    HEX4     : out std_logic_vector(7 downto 0);
    HEX5     : out std_logic_vector(7 downto 0);
    BUZZER   : out std_logic;                      -- GPIO_8  (header pin 9)
    MOLE_LED : out std_logic_vector(3 downto 0);   -- GPIO_10..13 (header pins 13..16)
    SERVO    : out std_logic_vector(3 downto 0);   -- GPIO_0..3 (header pins 1..4); only SERVO(0) is used
    IR       : in  std_logic_vector(3 downto 0)    -- GPIO_4..7   (header pins 5..8)
  );
end entity;

architecture rtl of whack_a_mole is

  -- ---------------- tunable game constants ----------------
  constant CLKS_PER_MS   : integer   := CLKS_PER_US * 1000;
  -- The MG996R needs about 0.3 s to swing 90 deg at 5 V, so all times below
  -- leave room for the mole to rise and to drop back down.
  constant QUICK_MS      : integer   := 700;    -- hit within 0.7 s of popping = quick hit (+3)
  constant COOLDOWN_MS   : integer   := 600;    -- a hole stays empty at least 0.6 s (servo returns)
  constant FLASH_MS      : integer   := 200;    -- LED flash length after a hit
  constant SENSOR_ACTIVE : std_logic := '0';    -- KY-032 output is LOW when it sees something
  constant GOLD          : integer   := N_MOLES - 1;   -- index of the golden-mole hole
  constant N_NORMAL      : integer   := N_MOLES - 1;   -- LED-mole holes: 0 .. N_NORMAL-1
  constant GOLD_EXTRA_MS : integer   := 800;    -- golden mole stays up 0.8 s longer (servo travel)
  -- The servo signal ramps smoothly over 0.4 s (see servo_pwm). Once the golden mole
  -- pops, the servo is always allowed to finish its rise, and hole 4's sensor is
  -- ignored while the servo is moving (so the moving ball can never "hit itself").
  constant GOLD_RISE_MS  : integer   := 600;
  constant GOLD_FALL_MS  : integer   := 600;

  type state_t is (S_OFF, S_READY, S_PLAYING, S_GAMEOVER);
  type age_arr is array (0 to 3) of integer range 0 to 4095;
  type pts_arr is array (0 to 3) of integer range 0 to 5;

  function count_up (v : std_logic_vector(3 downto 0)) return integer is
    variable n : integer range 0 to 4 := 0;
  begin
    for i in v'range loop
      if v(i) = '1' then
        n := n + 1;
      end if;
    end loop;
    return n;
  end function;

  -- ---------------- timing ----------------
  signal clk_cnt  : integer range 0 to CLKS_PER_MS - 1 := 0;
  signal tick_1ms : std_logic := '0';
  signal blink    : unsigned(9 downto 0) := (others => '0');   -- free-running ms counter
  signal blink_fast, blink_slow : std_logic;

  -- ---------------- inputs ----------------
  signal key_s1, key_s2, key_prev : std_logic_vector(1 downto 0) := "11";
  signal start_p, reset_p         : std_logic;                    -- one-clock pulses
  signal sw_s1, sw_s2             : std_logic_vector(3 downto 0) := (others => '0');
  signal is_on, use_ir            : std_logic;
  signal mode_sw                  : integer range 0 to 2;

  signal sw_db, sw_prev   : std_logic_vector(3 downto 0) := (others => '0');
  signal ir_db            : std_logic_vector(3 downto 0);
  signal ir_det, ir_prev  : std_logic_vector(3 downto 0) := (others => '0');
  signal hit_ev           : std_logic_vector(3 downto 0);
  signal hit_raw          : std_logic_vector(3 downto 0);
  signal active_holes     : std_logic_vector(3 downto 0);   -- '1' for holes 1..N_MOLES

  -- ---------------- game state ----------------
  signal state      : state_t := S_OFF;
  signal mode       : integer range 0 to 2 := MODE_EASY;
  signal score      : integer range 0 to 99 := 0;
  signal high       : integer range 0 to 99 := 0;   -- survives games, RESET and OFF
  signal time_left  : integer range 0 to GAME_SECONDS := GAME_SECONDS;
  signal sec_ms     : integer range 0 to 999 := 0;
  signal spawn_ms   : integer range 0 to 2047 := 0;
  signal mole_up    : std_logic_vector(3 downto 0) := (others => '0');
  signal mole_bonus : std_logic_vector(3 downto 0) := (others => '0');
  signal mole_age   : age_arr := (others => 0);   -- ms since the mole went up (or down)
  signal mole_pts   : pts_arr := (others => 1);   -- points a hit on each mole is worth right now
  signal flash_cnt  : integer range 0 to FLASH_MS := 0;
  signal check_high : std_logic := '0';
  signal lfsr       : std_logic_vector(15 downto 0) := x"ACE1";

  -- difficulty (depends on mode and, in RUSH, on time left)
  signal up_time    : integer range 0 to 2047 := 2000;
  signal gold_time  : integer range 0 to 4095 := 2800;   -- up time of the golden mole
  signal gold_up    : std_logic_vector(0 downto 0);
  signal gold_pwm   : std_logic_vector(0 downto 0);
  signal gold_cmd     : std_logic := '0';                  -- what the servo is told: '1' = UP
  signal gold_cmd_ms  : integer range 0 to 1023 := 0;      -- ms since the servo was told UP
  signal gold_down_ms : integer range 0 to 1023 := 1023;   -- ms since the servo was told DOWN
  signal gold_busy    : std_logic := '0';                  -- servo is moving: ignore sensor 4
  signal gold_mask    : std_logic_vector(3 downto 0);
  signal spawn_lim  : integer range 0 to 2047 := 1200;
  signal hole_ready : std_logic_vector(3 downto 0) := (others => '0');
  signal max_up    : integer range 1 to 2;

  -- ---------------- sound ----------------
  signal snd_play : std_logic := '0';
  signal snd_id   : integer range 0 to 7 := 0;

  -- ---------------- display digits ----------------
  signal blank_all : std_logic;
  signal d_t1, d_t0, d_s1, d_s0, d_h1, d_h0 : integer range 0 to 15;

begin

  -- =================================================================
  -- 1 ms tick, blink counter, random number generator
  -- =================================================================
  process (CLOCK_50)
  begin
    if rising_edge(CLOCK_50) then
      tick_1ms <= '0';
      if clk_cnt = CLKS_PER_MS - 1 then
        clk_cnt  <= 0;
        tick_1ms <= '1';
        blink    <= blink + 1;
      else
        clk_cnt <= clk_cnt + 1;
      end if;

      -- 16-bit LFSR (x^16 + x^14 + x^13 + x^11), runs every clock
      lfsr <= lfsr(14 downto 0) & (lfsr(15) xor lfsr(13) xor lfsr(12) xor lfsr(10));
    end if;
  end process;

  gen_active : for i in 0 to 3 generate
    active_holes(i) <= '1' when i < N_MOLES else '0';
  end generate;

  blink_fast <= blink(6);   -- ~8 Hz
  blink_slow <= blink(8);   -- ~2 Hz

  -- =================================================================
  -- Buttons and control switches (synchronised)
  -- =================================================================
  process (CLOCK_50)
  begin
    if rising_edge(CLOCK_50) then
      key_s1   <= KEY;
      key_s2   <= key_s1;
      key_prev <= key_s2;
      sw_s1    <= SW(3 downto 0);
      sw_s2    <= sw_s1;
    end if;
  end process;

  start_p <= key_prev(0) and not key_s2(0);   -- KEY0 pressed (falling edge)
  reset_p <= key_prev(1) and not key_s2(1);   -- KEY1 pressed
  is_on   <= sw_s2(0);
  use_ir  <= sw_s2(3);

  mode_sw <= MODE_RUSH when SW(2) = '1' else
             MODE_HARD when SW(1) = '1' else
             MODE_EASY;

  -- =================================================================
  -- Hit inputs: debounced switches (test) or debounced IR sensors (real)
  -- =================================================================
  gen_db : for i in 0 to 3 generate
    db_sw : entity work.debouncer
      generic map (STABLE_MS => 10)
      port map (clk => CLOCK_50, tick_1ms => tick_1ms, din => SW(6 + i), dout => sw_db(i));
    db_ir : entity work.debouncer
      generic map (STABLE_MS => 10)
      port map (clk => CLOCK_50, tick_1ms => tick_1ms, din => IR(i), dout => ir_db(i));
    ir_det(i) <= '1' when ir_db(i) = SENSOR_ACTIVE else '0';
  end generate;

  process (CLOCK_50)
  begin
    if rising_edge(CLOCK_50) then
      sw_prev <= sw_db;
      ir_prev <= ir_det;
    end if;
  end process;

  -- switch: any flip is a whack;  IR sensor: the hammer arrives over the hole
  hit_raw <= sw_db xor sw_prev when use_ir = '0' else
             ir_det and not ir_prev;
  -- holes not in use never count; hole 4 is ignored while its servo is moving
  gen_gmask : for i in 0 to 3 generate
    gold_mask(i) <= gold_busy when i = GOLD else '0';
  end generate;
  hit_ev  <= hit_raw and active_holes and not gold_mask;

  -- =================================================================
  -- Difficulty per mode
  -- =================================================================
  -- registered (one clock late, which no player can notice) to keep the
  -- main state machine fast enough for the 50 MHz clock
  process (CLOCK_50)
  begin
    if rising_edge(CLOCK_50) then
      if mode = MODE_EASY then
        up_time   <= 2000;
        gold_time <= 2000 + GOLD_EXTRA_MS;
        spawn_lim <= 1200;
      elsif mode = MODE_HARD then
        up_time   <= 1200;
        gold_time <= 1200 + GOLD_EXTRA_MS;
        spawn_lim <= 700;
      else
        up_time   <= 800 + time_left * 10;     -- RUSH: 1.4 s -> 0.8 s
        gold_time <= 800 + GOLD_EXTRA_MS + time_left * 10;
        spawn_lim <= 500 + time_left * 10;     -- RUSH: 1.1 s -> 0.5 s
      end if;

      -- a hole may pop again once its servo has had COOLDOWN_MS to come back down
      for i in 0 to 3 loop
        if mole_up(i) = '0' and mole_age(i) >= COOLDOWN_MS and
           (i /= GOLD or (gold_cmd = '0' and gold_down_ms >= GOLD_FALL_MS)) then
          hole_ready(i) <= '1';          -- golden hole: only once its servo is fully down
        else
          hole_ready(i) <= '0';
        end if;
      end loop;
    end if;
  end process;

  max_up    <= 1 when mode = MODE_EASY else 2;

  -- =================================================================
  -- Points each mole is worth if hit now (pre-computed every clock)
  --   bonus mole : 5    hit within QUICK_MS : 3    slower hit : 1
  -- =================================================================
  process (CLOCK_50)
  begin
    if rising_edge(CLOCK_50) then
      for i in 0 to 3 loop
        if mole_bonus(i) = '1' then
          mole_pts(i) <= 5;
        elsif mole_age(i) < QUICK_MS then
          mole_pts(i) <= 3;
        else
          mole_pts(i) <= 1;
        end if;
      end loop;
    end if;
  end process;

  -- =================================================================
  -- MAIN GAME STATE MACHINE
  -- =================================================================
  process (CLOCK_50)
    variable v_up    : std_logic_vector(3 downto 0);
    variable v_bonus : std_logic_vector(3 downto 0);
    variable v_age   : age_arr;
    variable v_score : integer range 0 to 99;
    variable pts     : integer range 0 to 5;
    variable idx, j  : integer range 0 to 3;
    variable placed  : boolean;
  begin
    if rising_edge(CLOCK_50) then
      snd_play <= '0';
      if flash_cnt > 0 and tick_1ms = '1' then
        flash_cnt <= flash_cnt - 1;
      end if;

      if is_on = '0' then
        -- ---------------- OFF ----------------
        state      <= S_OFF;
        score      <= 0;
        time_left  <= GAME_SECONDS;
        mole_up    <= (others => '0');
        mole_bonus <= (others => '0');
        flash_cnt  <= 0;
        check_high <= '0';
        -- 'high' is NOT cleared: high score survives OFF

      else
        case state is

          -- ---------------- OFF -> READY ----------------
          when S_OFF =>
            state     <= S_READY;
            score     <= 0;
            time_left <= GAME_SECONDS;

          -- ---------------- READY / GAME OVER ----------------
          when S_READY | S_GAMEOVER =>
            if check_high = '1' then
              -- first clock of GAME OVER: only a better score replaces the high score
              check_high <= '0';
              if score > high then
                high   <= score;
                snd_id <= SND_HIGHSCORE;
              else
                snd_id <= SND_GAMEOVER;
              end if;
              snd_play <= '1';
            elsif start_p = '1' then
              state      <= S_PLAYING;
              mode       <= mode_sw;                -- mode is locked for the whole game
              score      <= 0;
              time_left  <= GAME_SECONDS;
              sec_ms     <= 0;
              spawn_ms   <= 0;
              mole_up    <= (others => '0');
              mole_bonus <= (others => '0');
              mole_age   <= (others => COOLDOWN_MS);   -- every hole may pop right away
              snd_id     <= SND_START;
              snd_play   <= '1';
            elsif reset_p = '1' then
              state     <= S_READY;
              score     <= 0;
              time_left <= GAME_SECONDS;
            end if;

          -- ---------------- PLAYING ----------------
          when S_PLAYING =>
            if reset_p = '1' then
              -- RESET SCORE: score -> 0 and the game restarts (high score untouched)
              score      <= 0;
              time_left  <= GAME_SECONDS;
              sec_ms     <= 0;
              spawn_ms   <= 0;
              mole_up    <= (others => '0');
              mole_bonus <= (others => '0');
              mole_age   <= (others => 0);             -- let all servos settle down first
              snd_id     <= SND_START;
              snd_play   <= '1';

            else
              v_up    := mole_up;
              v_bonus := mole_bonus;
              v_age   := mole_age;
              v_score := score;

              -- 1) player whacks
              for i in 0 to 3 loop
                if hit_ev(i) = '1' then
                  if v_up(i) = '1' then
                    -- SUCCESS: mole was up
                    pts := mole_pts(i);
                    if pts = 5 then
                      snd_id <= SND_BONUS;
                    elsif pts = 3 then
                      snd_id <= SND_QUICK;
                    else
                      snd_id <= SND_HIT;
                    end if;
                    if v_score + pts > 99 then
                      v_score := 99;
                    else
                      v_score := v_score + pts;
                    end if;
                    v_up(i)    := '0';                -- mole goes back down
                    v_bonus(i) := '0';
                    v_age(i)   := 0;                  -- start this hole's cooldown
                    flash_cnt  <= FLASH_MS;
                  else
                    -- FAIL: empty hole
                    if v_score > 0 then
                      v_score := v_score - 1;
                    end if;
                    snd_id <= SND_MISS;
                  end if;
                  snd_play <= '1';
                end if;
              end loop;

              if tick_1ms = '1' then
                -- 2) moles that stayed up too long hide again (player missed them);
                --    empty holes count their cooldown
                for i in 0 to 3 loop
                  if v_up(i) = '1' then
                    if (i /= GOLD and v_age(i) >= up_time - 1) or
                       (i  = GOLD and v_age(i) >= gold_time - 1) then
                      v_up(i)    := '0';
                      v_bonus(i) := '0';
                      v_age(i)   := 0;
                    else
                      v_age(i) := v_age(i) + 1;
                    end if;
                  elsif v_age(i) < COOLDOWN_MS then
                    v_age(i) := v_age(i) + 1;
                  end if;
                end loop;

                -- 3) pop up a new mole
                --    1 in 8 chance: the GOLDEN mole (servo hole), if it is free;
                --    otherwise an LED mole at a random free LED hole
                if spawn_ms >= spawn_lim - 1 then
                  spawn_ms <= 0;
                  placed   := false;
                  if count_up(v_up) < max_up then
                    if lfsr(7 downto 5) = "000" and v_up(GOLD) = '0' and hole_ready(GOLD) = '1' then
                      v_up(GOLD)    := '1';
                      v_age(GOLD)   := 0;
                      v_bonus(GOLD) := '1';
                      placed        := true;
                    end if;
                    idx := to_integer(unsigned(lfsr(1 downto 0))) mod N_NORMAL;
                    for k in 0 to N_NORMAL - 1 loop
                      j := (idx + k) mod N_NORMAL;
                      if (not placed) and v_up(j) = '0' and hole_ready(j) = '1' then
                        v_up(j)    := '1';
                        v_age(j)   := 0;
                        v_bonus(j) := '0';
                        placed     := true;
                      end if;
                    end loop;
                  end if;
                else
                  spawn_ms <= spawn_ms + 1;
                end if;

                -- 4) game countdown
                if sec_ms = 999 then
                  sec_ms <= 0;
                  if time_left <= 1 then
                    -- GAME OVER
                    time_left  <= 0;
                    state      <= S_GAMEOVER;
                    check_high <= '1';               -- compare with high score next clock
                    v_up       := (others => '0');
                    v_bonus    := (others => '0');
                  else
                    time_left <= time_left - 1;
                  end if;
                else
                  sec_ms <= sec_ms + 1;
                end if;
              end if;

              mole_up    <= v_up;
              mole_bonus <= v_bonus;
              mole_age   <= v_age;
              score      <= v_score;
            end if;
        end case;
      end if;
    end if;
  end process;

  -- =================================================================
  -- OUTPUTS
  -- =================================================================

  -- Sound
  u_sound : entity work.sound_player
    port map (clk => CLOCK_50, tick_1ms => tick_1ms, enable => is_on,
              play => snd_play, sound => snd_id, buzz => BUZZER, busy => open);

  -- ONE servo (header pin 1) pops the golden mole up and down.
  -- gold_cmd follows the golden mole, but once it goes UP it stays UP for at
  -- least GOLD_RISE_MS, so the servo always finishes its rise.
  process (CLOCK_50)
  begin
    if rising_edge(CLOCK_50) then
      if mole_up(GOLD) = '1' then
        gold_cmd <= '1';
      elsif gold_cmd = '1' and gold_cmd_ms >= GOLD_RISE_MS then
        gold_cmd <= '0';
      end if;

      if gold_cmd = '0' then
        gold_cmd_ms <= 0;
      elsif tick_1ms = '1' and gold_cmd_ms < 1023 then
        gold_cmd_ms <= gold_cmd_ms + 1;
      end if;

      if gold_cmd = '1' then
        gold_down_ms <= 0;
      elsif tick_1ms = '1' and gold_down_ms < 1023 then
        gold_down_ms <= gold_down_ms + 1;
      end if;

      -- moving = still rising, or still falling
      if (gold_cmd = '1' and (gold_cmd_ms < GOLD_RISE_MS or mole_up(GOLD) = '0')) or
         (gold_cmd = '0' and gold_down_ms < GOLD_FALL_MS) then
        gold_busy <= '1';
      else
        gold_busy <= '0';
      end if;
    end if;
  end process;

  gold_up(0) <= gold_cmd;
  u_servo : entity work.servo_pwm
    generic map (N => 1, CLKS_PER_US => CLKS_PER_US, DOWN_US => SERVO_DOWN_US, UP_US => SERVO_UP_US)
    port map (clk => CLOCK_50, up => gold_up, pwm => gold_pwm);
  SERVO(0)          <= gold_pwm(0);
  SERVO(3 downto 1) <= (others => '0');      -- not used (no servo connected)

  -- Mole LEDs: solid = LED mole, blinking = golden mole
  process (state, mole_up, mole_bonus, blink_fast, blink_slow, active_holes)
  begin
    for i in 0 to 3 loop
      if state = S_PLAYING then
        MOLE_LED(i) <= mole_up(i) and ((not mole_bonus(i)) or blink_fast);
      elsif state = S_GAMEOVER then
        MOLE_LED(i) <= blink_slow and active_holes(i);
      else
        MOLE_LED(i) <= '0';
      end if;
    end loop;
  end process;

  -- Board LEDs
  process (is_on, state, mode_sw, flash_cnt, blink_slow)
  begin
    LEDR    <= (others => '0');
    LEDR(0) <= is_on;
    case state is
      when S_READY =>
        if mode_sw = MODE_EASY then LEDR(1) <= '1';
        elsif mode_sw = MODE_HARD then LEDR(2) <= '1';
        else LEDR(3) <= '1';
        end if;
      when S_PLAYING =>
        if flash_cnt > 0 then
          LEDR(9 downto 1) <= (others => '1');
        end if;
      when S_GAMEOVER =>
        LEDR(9 downto 1) <= (others => blink_slow);
      when others =>
        null;
    end case;
  end process;

  -- 7-segment: time | score | high score
  blank_all <= '1' when state = S_OFF else '0';
  d_t1 <= time_left / 10;   d_t0 <= time_left mod 10;
  d_s1 <= score / 10;       d_s0 <= score mod 10;
  d_h1 <= high / 10;        d_h0 <= high mod 10;

  u_hex5 : entity work.seg7_decoder port map (digit => d_t1, blank => blank_all, seg => HEX5);
  u_hex4 : entity work.seg7_decoder port map (digit => d_t0, blank => blank_all, seg => HEX4);
  u_hex3 : entity work.seg7_decoder port map (digit => d_s1, blank => blank_all, seg => HEX3);
  u_hex2 : entity work.seg7_decoder port map (digit => d_s0, blank => blank_all, seg => HEX2);
  u_hex1 : entity work.seg7_decoder port map (digit => d_h1, blank => blank_all, seg => HEX1);
  u_hex0 : entity work.seg7_decoder port map (digit => d_h0, blank => blank_all, seg => HEX0);

end architecture;
