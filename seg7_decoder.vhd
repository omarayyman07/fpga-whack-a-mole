-- =====================================================================
-- seg7_decoder.vhd  -  One digit (0-9) to the DE10-Lite 7-segment display
-- The displays are common anode: a segment is ON when its bit is '0'.
-- Output bit order: (7)=DP, (6)=g, (5)=f, (4)=e, (3)=d, (2)=c, (1)=b, (0)=a
-- =====================================================================
library ieee;
use ieee.std_logic_1164.all;

entity seg7_decoder is
  port (
    digit : in  integer range 0 to 15;
    blank : in  std_logic;                       -- '1' = display completely off
    seg   : out std_logic_vector(7 downto 0)
  );
end entity;

architecture rtl of seg7_decoder is
  signal s : std_logic_vector(6 downto 0);
begin
  with digit select
    s <= "1000000" when 0,
         "1111001" when 1,
         "0100100" when 2,
         "0110000" when 3,
         "0011001" when 4,
         "0010010" when 5,
         "0000010" when 6,
         "1111000" when 7,
         "0000000" when 8,
         "0010000" when 9,
         "0111111" when 10,     -- "-"
         "1111111" when others; -- blank

  seg <= "11111111" when blank = '1' else ('1' & s);   -- DP always off
end architecture;
