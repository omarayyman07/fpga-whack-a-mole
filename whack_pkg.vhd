-- =====================================================================
-- whack_pkg.vhd  -  Shared constants for the Whack-a-Mole project
-- =====================================================================
library ieee;
use ieee.std_logic_1164.all;

package whack_pkg is

  -- Sound IDs understood by sound_player
  constant SND_START     : integer := 0;  -- game started / restarted
  constant SND_HIT       : integer := 1;  -- normal hit (+1)
  constant SND_QUICK     : integer := 2;  -- fast-reaction hit (+3)
  constant SND_BONUS     : integer := 3;  -- bonus (golden) mole hit (+5)  [special event]
  constant SND_MISS      : integer := 4;  -- whacked an empty hole (-1)
  constant SND_GAMEOVER  : integer := 5;  -- time is up
  constant SND_HIGHSCORE : integer := 6;  -- time is up AND new high score [special event]

  -- Game modes (selected with SW2..SW1 before pressing START)
  constant MODE_EASY : integer := 0;      -- SW2=0, SW1=0
  constant MODE_HARD : integer := 1;      -- SW2=0, SW1=1
  constant MODE_RUSH : integer := 2;      -- SW2=1       (speeds up as time runs out)

end package;
