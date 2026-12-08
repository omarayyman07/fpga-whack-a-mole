-- =====================================================================
-- servo_pwm.vhd  -  50 Hz PWM for N hobby servos (MG996R / SG90)
-- Each servo gets a pulse every 20 ms:
--   up(i) = '0'  ->  moves to DOWN_US microseconds pulse  (mole hidden)
--   up(i) = '1'  ->  moves to UP_US   microseconds pulse  (mole popped up)
--
-- SMOOTH RAMP: the pulse width does not jump from DOWN to UP in one step.
-- Every 20 ms frame it moves RAMP_US closer to the target (default 50 us per
-- frame, so a 1000 us / 90 deg move takes 20 frames = 0.4 s). The servo then
-- follows smoothly instead of pulling a big current spike, which can make
-- the servo's electronics reset on a small power supply. RAMP_US = 0 jumps.
--
-- SOFT START: after power-up the servos are switched on one at a time,
-- START_FRAMES x 20 ms apart (default 15 frames = 0.3 s).
-- =====================================================================
library ieee;
use ieee.std_logic_1164.all;

entity servo_pwm is
  generic (
    N            : integer := 4;
    CLKS_PER_US  : integer := 50;      -- 50 MHz clock
    DOWN_US      : integer := 1000;
    UP_US        : integer := 2000;
    RAMP_US      : integer := 50;      -- pulse change per 20 ms frame (0 = jump)
    START_FRAMES : integer := 15       -- 15 x 20 ms = 0.3 s between servos
  );
  port (
    clk : in  std_logic;
    up  : in  std_logic_vector(N - 1 downto 0);
    pwm : out std_logic_vector(N - 1 downto 0)
  );
end entity;

architecture rtl of servo_pwm is
  constant PERIOD_CLKS : integer := 20_000 * CLKS_PER_US;   -- 20 ms
  constant DOWN_CLKS   : integer := DOWN_US * CLKS_PER_US;
  constant UP_CLKS     : integer := UP_US   * CLKS_PER_US;
  constant STEP_CLKS   : integer := RAMP_US * CLKS_PER_US;
  constant ALL_ON      : integer := (N + 1) * START_FRAMES;

  type pos_arr is array (0 to N - 1) of integer range 0 to PERIOD_CLKS;

  signal cnt    : integer range 0 to PERIOD_CLKS - 1 := 0;
  signal frames : integer range 0 to ALL_ON := 0;          -- 20 ms frames since power-up
  signal enable : std_logic_vector(N - 1 downto 0) := (others => '0');
  signal pos    : pos_arr := (others => DOWN_CLKS);        -- current pulse width (clocks)
begin
  process (clk)
    variable target : integer range 0 to PERIOD_CLKS;
  begin
    if rising_edge(clk) then
      if cnt = PERIOD_CLKS - 1 then
        cnt <= 0;
        if frames < ALL_ON then
          frames <= frames + 1;
        end if;

        -- once per frame: move every servo's pulse one ramp step toward its target
        for i in 0 to N - 1 loop
          if up(i) = '1' then target := UP_CLKS; else target := DOWN_CLKS; end if;
          if STEP_CLKS = 0 then
            pos(i) <= target;
          elsif pos(i) < target then
            if target - pos(i) <= STEP_CLKS then pos(i) <= target; else pos(i) <= pos(i) + STEP_CLKS; end if;
          elsif pos(i) > target then
            if pos(i) - target <= STEP_CLKS then pos(i) <= target; else pos(i) <= pos(i) - STEP_CLKS; end if;
          end if;
        end loop;
      else
        cnt <= cnt + 1;
      end if;

      -- soft start: servo i is switched on after (i+1) x START_FRAMES frames
      for i in 0 to N - 1 loop
        if frames >= (i + 1) * START_FRAMES then
          enable(i) <= '1';
        end if;
      end loop;

      for i in 0 to N - 1 loop
        if enable(i) = '1' and cnt < pos(i) then
          pwm(i) <= '1';
        else
          pwm(i) <= '0';
        end if;
      end loop;
    end if;
  end process;
end architecture;
