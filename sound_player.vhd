-- =====================================================================
-- sound_player.vhd  -  Beep patterns for an ACTIVE buzzer (TMB12A05)
-- An active buzzer beeps whenever its input is '1'. Every sound is a
-- pattern of up to 8 ON/OFF steps, each with its own length in ms,
-- generated purely with digital timing logic.
-- A new 'play' request interrupts whatever is playing.
-- =====================================================================
library ieee;
use ieee.std_logic_1164.all;
use work.whack_pkg.all;

entity sound_player is
  port (
    clk      : in  std_logic;
    tick_1ms : in  std_logic;
    enable   : in  std_logic;                 -- '0' = silent (system OFF)
    play     : in  std_logic;                 -- one-clock pulse: start 'sound'
    sound    : in  integer range 0 to 7;
    buzz     : out std_logic;                 -- to BC547 base (via 1k)
    busy     : out std_logic
  );
end entity;

architecture rtl of sound_player is
  type ms_arr is array (0 to 7) of integer range 0 to 1000;
  type pat_t is record
    steps  : integer range 1 to 8;
    on_off : std_logic_vector(0 to 7);
    ms     : ms_arr;
  end record;
  type pat_table_t is array (0 to 7) of pat_t;

  constant PATTERNS : pat_table_t := (
    -- SND_START     : beep . beep
    SND_START     => (3, "10100000", (120, 80, 120, 0, 0, 0, 0, 0)),
    -- SND_HIT       : one short blip
    SND_HIT       => (1, "10000000", (60, 0, 0, 0, 0, 0, 0, 0)),
    -- SND_QUICK     : double blip
    SND_QUICK     => (3, "10100000", (50, 50, 50, 0, 0, 0, 0, 0)),
    -- SND_BONUS     : rapid triple + long  (special event)
    SND_BONUS     => (7, "10101010", (50, 50, 50, 50, 50, 50, 300, 0)),
    -- SND_MISS      : one long low-feeling buzz
    SND_MISS      => (1, "10000000", (400, 0, 0, 0, 0, 0, 0, 0)),
    -- SND_GAMEOVER  : long . short . long
    SND_GAMEOVER  => (5, "10101000", (500, 150, 150, 150, 800, 0, 0, 0)),
    -- SND_HIGHSCORE : long, three quick, very long  (special event)
    SND_HIGHSCORE => (7, "10101010", (300, 100, 100, 100, 100, 100, 700, 0)),
    -- unused
    7             => (1, "00000000", (1, 0, 0, 0, 0, 0, 0, 0))
  );

  signal playing : std_logic := '0';
  signal cur     : integer range 0 to 7 := 0;
  signal step    : integer range 0 to 7 := 0;
  signal ms_cnt  : integer range 0 to 1023 := 0;
begin

  process (clk)
  begin
    if rising_edge(clk) then
      if enable = '0' then
        playing <= '0';
        step    <= 0;
        ms_cnt  <= 0;
      elsif play = '1' then
        playing <= '1';
        cur     <= sound;
        step    <= 0;
        ms_cnt  <= 0;
      elsif playing = '1' and tick_1ms = '1' then
        if ms_cnt >= PATTERNS(cur).ms(step) - 1 then
          ms_cnt <= 0;
          if step = PATTERNS(cur).steps - 1 then
            playing <= '0';
            step    <= 0;
          else
            step <= step + 1;
          end if;
        else
          ms_cnt <= ms_cnt + 1;
        end if;
      end if;
    end if;
  end process;

  buzz <= PATTERNS(cur).on_off(step) when playing = '1' else '0';
  busy <= playing;

end architecture;
