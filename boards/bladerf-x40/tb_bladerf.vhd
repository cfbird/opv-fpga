-- MODE 0: samples through the registers into the receiver;  3: through the registers into the filter;  1, 2: samples from the radio side, stream carries filtered samples or frames
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all; use ieee.std_logic_textio.all; use std.textio.all;
entity tb_bladerf is generic (MODE : natural := 2; FIN : string := "x.i16"; FOUT : string := "x.log"; TAIL : natural := 4000); end entity;
architecture t of tb_bladerf is
  signal clk, rclk, nclk, rv, own, ov, stop, seq, go : std_logic := '0'; signal ri, rq, oi, oq : signed(15 downto 0) := (others => '0'); signal wr, rd : std_logic_vector(31 downto 0) := (others => '0'); type cf is file of character;
begin
  clk <= not clk after 8.6805 ns when stop = '0' else '0'; rclk <= not rclk after 72.071 ns when stop = '0' else '0'; nclk <= not nclk after 6.25 ns when stop = '0' else '0';
  dut : entity work.opv_rx_bladerf port map (clk, '1', rclk, rv, ri, rq, own, ov, oi, oq, nclk, wr, rd);
  process (rclk) file fo : text open write_mode is FOUT; variable l : line; begin if rising_edge(rclk) then
    if own = '1' and ov = '1' then hwrite(l, std_logic_vector(oq) & std_logic_vector(oi)); writeline(fo, l); end if; end if; end process;
  process
    file f : cf open read_mode is FIN; variable a, b, c, d : character; variable i, q : signed(15 downto 0); variable idle, n, seen, v : natural := 0; variable l : line; variable s : std_logic := '1'; variable x : std_logic_vector(31 downto 0);
    procedure cmd(c : natural; v : std_logic_vector(27 downto 0)) is begin wait until rising_edge(nclk); wr <= s & std_logic_vector(to_unsigned(c, 3)) & v; s := not s; end procedure;
    procedure get(a : natural; x : out std_logic_vector(31 downto 0)) is begin cmd(0, std_logic_vector(to_unsigned(a, 28))); wait for 1 us; wait until rising_edge(nclk); x := rd; end procedure;
    procedure smp is begin if endfile(f) then i := (others => '0'); q := (others => '0'); idle := idle + 1; else read(f, a); read(f, b); read(f, c); read(f, d);
      i := signed(to_unsigned(character'pos(b), 8) & to_unsigned(character'pos(a), 8)); q := signed(to_unsigned(character'pos(d), 8) & to_unsigned(character'pos(c), 8)); end if; end procedure;
  begin
    wait for 2 us; get(0, x); assert x = x"4F505601" report "no ID" severity failure;
    if MODE = 0 or MODE = 3 then
      cmd(1, x"0000003"); wait for 2 us;
      while idle < TAIL loop smp;
        if MODE = 0 then cmd(3, std_logic_vector(i(15 downto 2)) & std_logic_vector(q(15 downto 2))); wait for 2.3 us; else cmd(2, std_logic_vector(i(13 downto 0)) & std_logic_vector(q(13 downto 0))); wait for 280 ns; end if;
        n := n + 1; if n mod 2000 = 0 or idle = TAIL then get(2, x); v := to_integer(unsigned(x));
          while seen < v loop seen := seen + 1; for w in 0 to 33 loop get(256 + 64*(seen mod 4) + w, x); for k in 0 to 3 loop if 4*w+k < 134 then hwrite(l, x(8*k+7 downto 8*k)); end if; end loop; end loop; writeline(output, l); end loop; end if;
      end loop;
    else
      if MODE = 1 then cmd(1, x"0000005"); else cmd(1, x"0000009"); end if; wait for 2 us; wait until rising_edge(rclk);
      while idle < TAIL loop smp; ri <= i; rq <= q; rv <= '1'; wait until rising_edge(rclk); rv <= '0'; wait until rising_edge(rclk); end loop;
    end if;
    wait for 10 us; for a in 1 to 6 loop get(a, x); write(l, string'("R")); write(l, a); write(l, ' '); hwrite(l, x); writeline(output, l); end loop; stop <= '1'; wait;
  end process;
end architecture;
