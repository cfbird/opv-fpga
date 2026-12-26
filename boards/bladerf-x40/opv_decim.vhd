-- 3468.8 kS/s in, 433.6 kS/s out.  Shifts the signal at +867.2 kHz (a quarter of the sample rate) to zero, filters (opv_taps), keeps every 8th sample.
-- Needs 118 clocks per output sample.  Same numbers as decim.cpp.
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all; use work.opv_taps.all;
entity opv_decim is
  port (clk, rst : in std_logic;
        x_stb : in std_logic; xi, xq : in signed(15 downto 0);
        y_stb : out std_logic; yi, yq : out signed(15 downto 0));
end entity;
architecture rtl of opv_decim is
  type ram_t is array (0 to 127) of std_logic_vector(31 downto 0); signal ram : ram_t := (others => (others => '0')); signal rd : std_logic_vector(31 downto 0) := (others => '0');
  signal wp, ra, k : unsigned(6 downto 0) := (others => '0'); signal run : std_logic := '0'; signal c1, c2 : signed(15 downto 0) := (others => '0'); signal r1 : unsigned(1 downto 0) := "00";
  signal v, l : std_logic_vector(1 to 4) := (others => '0');           -- v: a product is on its way; l: it is the last one
  signal ai, aq : signed(16 downto 0) := (others => '0'); signal mi, mq : signed(32 downto 0) := (others => '0'); signal si, sq : signed(36 downto 0) := (others => '0');
  function fin(s : signed(36 downto 0)) return signed is variable r : signed(36 downto 0);
  begin r := shift_right(s + 8192, 14); if r > 32767 then r := to_signed(32767, 37); elsif r < -32768 then r := to_signed(-32768, 37); end if; return r(15 downto 0); end function;
begin
  process (clk) begin if rising_edge(clk) then if x_stb = '1' then ram(to_integer(wp)) <= std_logic_vector(xi) & std_logic_vector(xq); end if; rd <= ram(to_integer(ra)); end if; end process;
  process (clk) variable i, q : signed(16 downto 0); begin if rising_edge(clk) then
    y_stb <= '0'; v <= '0' & v(1 to 3); l <= '0' & l(1 to 3);
    if x_stb = '1' then wp <= wp + 1; if wp(2 downto 0) = 7 then run <= '1'; ra <= wp; k <= (others => '0'); end if; end if;
    -- 1: read sample and tap (the sample being written now is read one clock later, when it is there)
    if run = '1' then ra <= ra - 1; k <= k + 1; v(1) <= '1'; if k = NTAPS-1 then run <= '0'; l(1) <= '1'; end if; c1 <= to_signed(TAPS(to_integer(k)), 16); r1 <= k(1 downto 0); end if;
    -- 2: times j^k
    i := resize(signed(rd(31 downto 16)), 17); q := resize(signed(rd(15 downto 0)), 17); c2 <= c1;
    case r1 is when "00" => ai <= i; aq <= q; when "01" => ai <= -q; aq <= i; when "10" => ai <= -i; aq <= -q; when others => ai <= q; aq <= -i; end case;
    -- 3: multiply;  4: add up
    mi <= ai * c2; mq <= aq * c2;
    if v(3) = '1' then si <= si + mi; sq <= sq + mq; end if;
    if l(4) = '1' then yi <= fin(si); yq <= fin(sq); y_stb <= '1'; si <= (others => '0'); sq <= (others => '0'); end if;
    if rst = '1' then wp <= (others => '0'); run <= '0'; v <= (others => '0'); l <= (others => '0'); si <= (others => '0'); sq <= (others => '0'); end if;
  end if; end process;
end architecture;
