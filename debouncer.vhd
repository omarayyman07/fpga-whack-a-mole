-- =====================================================================
-- debouncer.vhd  -  Cleans up a noisy input (slide switch or IR sensor)
-- The output only changes after the input has been stable for STABLE_MS
-- milliseconds. Includes a 2-flip-flop synchroniser.
-- =====================================================================
library ieee;
use ieee.std_logic_1164.all;

entity debouncer is
  generic (
    STABLE_MS : integer := 10
  );
  port (
    clk      : in  std_logic;
    tick_1ms : in  std_logic;     -- one-clock pulse every millisecond
    din      : in  std_logic;     -- raw input
    dout     : out std_logic      -- clean output
  );
end entity;

architecture rtl of debouncer is
  signal s1, s2 : std_logic := '0';
  signal state  : std_logic := '0';
  signal cnt    : integer range 0 to STABLE_MS := 0;
begin
  process (clk)
  begin
    if rising_edge(clk) then
      s1 <= din;
      s2 <= s1;

      if s2 = state then
        cnt <= 0;                         -- input agrees with output: nothing to do
      elsif tick_1ms = '1' then
        if cnt = STABLE_MS - 1 then
          state <= s2;                    -- stable long enough: accept new value
          cnt   <= 0;
        else
          cnt <= cnt + 1;
        end if;
      end if;
    end if;
  end process;

  dout <= state;
end architecture;
