-- SPDX-FileCopyrightText: 2026-2027 Harald Pretl
-- Johannes Kepler University, Department for Integrated Circuits
-- SPDX-License-Identifier: Apache-2.0

library ieee; use ieee.std_logic_1164.all;
entity inv is port (a : in std_logic; y : out std_logic); end;
architecture rtl of inv is begin y <= not a; end;
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
entity cnt is port (clk, rst : in std_logic; q : out unsigned(3 downto 0); n : out std_logic); end;
architecture rtl of cnt is begin
  process(clk, rst) begin
    if rst = '1' then q <= (others => '0'); elsif rising_edge(clk) then q <= q + 1; end if;
  end process;
  u_inv: entity work.inv port map (a => q(0), y => n);
end;
