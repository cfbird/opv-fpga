-- The compact receiver in the bladeRF x40: input filter, control words over the expansion port registers, decoded frames in the USB sample stream.
--
-- Control words (bladerf_expansion_gpio_write).  Bit 31: change it with every word;  30..28: command;  27..0: value
--   0  choose what bladerf_expansion_gpio_read returns: 0 "OPV"&version, 1 flags, 2 frames delivered, 3 carrier (2^32 = 433.6 kHz), 4 and 5 checksums, 6 samples taken,
--      256 + 64*page + w: four bytes of the frame in that page (page = frames mod 4, w = 0..33, first byte lowest; not while the stream carries frames)
--   1  bit 0: restart the receiver;  bit 1: take samples from commands 2 and 3 instead of the radio;  bits 3..2: stream carries 0 the radio's samples, 1 the filtered samples, 2 frames
--   2  a test sample for the filter, I in 27..14, Q in 13..0;    3  the same for the receiver, times four
-- Flags: gain shift 11..8, stream choice 5..4, test 3, samples lost 2, locked 1, tracking 0
-- Frames in the stream, one word per 433.6 kHz sample: 0 when there is nothing to say; else x"4F505631", frame number, flags, carrier, 34 words of frame (134 bytes, first byte lowest)
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
entity opv_rx_bladerf is
  port (clk, locked : in std_logic;                                                                      -- 57.6 MHz; at least 128 clocks per 433.6 kHz sample
        rclk : in std_logic; rv : in std_logic; ri, rq : in signed(15 downto 0);                        -- the radio's samples, 3468.8 kS/s
        own : out std_logic; ov : out std_logic; oi, oq : out signed(15 downto 0);                       -- words for the USB stream, used when own = 1
        nclk : in std_logic; wr : in std_logic_vector(31 downto 0); rd : out std_logic_vector(31 downto 0));
end entity;
architecture rtl of opv_rx_bladerf is
  constant ID : std_logic_vector(31 downto 0) := x"4F505601"; constant HEAD : std_logic_vector(31 downto 0) := x"4F505631";
  -- between the clocks: a word is held still and a bit changes once; the other side acts three clocks after it sees the change
  signal rh, nh, sw : std_logic_vector(31 downto 0) := (others => '0'); signal rt, nt, st : std_logic := '0'; signal rs, ns, ss : std_logic_vector(2 downto 0) := "000";
  signal lk : std_logic_vector(1 downto 0) := "00"; signal m0, m1 : std_logic := '0';
  signal rc : unsigned(3 downto 0) := (others => '1'); signal r, test, xs, ys, cs, ts : std_logic := '0'; signal smode : unsigned(1 downto 0) := "00";
  signal xi, xq, yi, yq, ci, cq, ti, tq : signed(15 downto 0) := (others => '0');
  signal lost, trk, lck, s1s, es, ef, ea, dd, dg, dp : std_logic; signal frames : unsigned(31 downto 0); signal ra : unsigned(9 downto 0) := (others => '0'); signal rb : std_logic_vector(7 downto 0);
  signal car : signed(31 downto 0); signal sh : unsigned(3 downto 0); signal s0, s1 : signed(7 downto 0); signal eb : signed(10 downto 0); signal ean, ds : unsigned(15 downto 0); signal dh : std_logic_vector(1 downto 0); signal dm, dw : unsigned(13 downto 0);
  signal h1, h2, w, snap, flags : std_logic_vector(31 downto 0) := (others => '0'); signal taken, sent : unsigned(31 downto 0) := (others => '0');
  signal sel, fw : unsigned(7 downto 0) := (others => '0'); signal fsel : std_logic := '0'; signal b, b1, b2 : unsigned(1 downto 0) := "00"; signal k : unsigned(5 downto 0) := (others => '0');
begin
  process (rclk) begin if rising_edge(rclk) then
    if rv = '1' then rh <= std_logic_vector(ri) & std_logic_vector(rq); rt <= not rt; end if;
    ss <= ss(1 downto 0) & st; ov <= '0'; if ss(2) /= ss(1) then oi <= signed(sw(15 downto 0)); oq <= signed(sw(31 downto 16)); ov <= '1'; end if;
    if smode = 0 then m0 <= '0'; else m0 <= '1'; end if; m1 <= m0; own <= m1;
  end if; end process;
  process (nclk) begin if rising_edge(nclk) then if wr /= nh then nh <= wr; nt <= not nt; end if; end if; end process;

  dec : entity work.opv_decim port map (clk => clk, rst => r, x_stb => xs, xi => xi, xq => xq, y_stb => ys, yi => yi, yq => yq);
  core : entity work.rx_core port map (clk => clk, rst => r, stb => cs, xi => ci, xq => cq, room => open, lost => lost, frames => frames, raddr => ra, rdata => rb, tracking => trk, locked => lck,
    carrier => car, shift => sh, s_stb => s1s, s0 => s0, s1 => s1, e_stb => es, e_found => ef, e_apply => ea, e_bin => eb, e_ang => ean, d_done => dd, d_good => dg, d_put => dp, d_start => ds, d_hyp => dh, d_metric => dm, d_weight => dw, behind => open, busy => open);
  flags <= x"00000" & std_logic_vector(sh) & "00" & std_logic_vector(smode) & test & lost & lck & trk;

  process (clk) variable v : std_logic_vector(27 downto 0); variable go : boolean; variable nx : unsigned(31 downto 0); begin if rising_edge(clk) then
    lk <= lk(0) & locked; rs <= rs(1 downto 0) & rt; ns <= ns(1 downto 0) & nt; v := nh(27 downto 0); go := ns(2) /= ns(1);
    if lk(1) = '0' or (go and nh(30 downto 28) = "001" and v(0) = '1') then rc <= (others => '1'); elsif rc /= 0 then rc <= rc - 1; end if;
    if rc /= 0 then r <= '1'; else r <= '0'; end if;
    -- samples into the filter and into the receiver
    xs <= '0'; ts <= '0';
    if test = '0' then if rs(2) /= rs(1) then xs <= '1'; xi <= signed(rh(31 downto 16)); xq <= signed(rh(15 downto 0)); end if;
    elsif go then
      if nh(30 downto 28) = "010" then xs <= '1'; elsif nh(30 downto 28) = "011" then ts <= '1'; end if;
      xi <= resize(signed(v(27 downto 14)), 16); xq <= resize(signed(v(13 downto 0)), 16); ti <= signed(v(27 downto 14)) & "00"; tq <= signed(v(13 downto 0)) & "00";
    end if;
    if ts = '1' then ci <= ti; cq <= tq; else ci <= yi; cq <= yq; end if; cs <= ys or ts;
    if go and nh(30 downto 28) = "001" then test <= v(1); smode <= unsigned(v(3 downto 2)); end if;
    -- checksums as on the B210: turn left by one, then exclusive-or
    if s1s = '1' then h1 <= (h1(30 downto 0) & h1(31)) xor (x"5300" & std_logic_vector(s0) & std_logic_vector(s1)); elsif es = '1' then h1 <= (h1(30 downto 0) & h1(31)) xor ("001" & ef & ea & std_logic_vector(eb) & std_logic_vector(ean)); end if;
    if dd = '1' then h2 <= (h2(30 downto 0) & h2(31)) xor (dg & dp & std_logic_vector(dm) & dh & std_logic_vector(dw)); end if;
    if cs = '1' then taken <= taken + 1; end if;
    if r = '1' then h1 <= (others => '0'); h2 <= (others => '0'); taken <= (others => '0'); end if;
    -- four bytes of a frame, read round and round
    b <= b + 1; ra <= fw & b; b1 <= b; b2 <= b1; w(8*to_integer(b2)+7 downto 8*to_integer(b2)) <= rb;
    -- registers
    if go and nh(30 downto 28) = "000" then sel <= unsigned(v(7 downto 0)); fsel <= v(8);
      case v(2 downto 0) is when "000" => snap <= ID; when "001" => snap <= flags; when "010" => snap <= std_logic_vector(frames); when "011" => snap <= std_logic_vector(car);
        when "100" => snap <= h1; when "101" => snap <= h2; when "110" => snap <= std_logic_vector(taken); when others => snap <= (others => '0'); end case; end if;
    if fsel = '1' then rd <= w; else rd <= snap; end if;
    -- the USB stream: one word per filtered sample
    if smode /= 2 then k <= (others => '0'); sent <= frames; fw <= sel; end if;
    if ys = '1' then
      if smode = 1 then sw <= std_logic_vector(yq) & std_logic_vector(yi); st <= not st;
      elsif smode = 2 then st <= not st; k <= k + 1;
        case to_integer(k) is
          when 0 => if frames = sent then sw <= (others => '0'); k <= k; else sw <= HEAD; nx := sent + 1; if frames - sent > 3 then nx := frames - 1; end if; sent <= nx; fw <= nx(1 downto 0) & "000000"; end if;
          when 1 => sw <= std_logic_vector(sent);
          when 2 => sw <= flags;
          when 3 => sw <= std_logic_vector(car);
          when others => sw <= w; fw(5 downto 0) <= fw(5 downto 0) + 1; if k = 37 then k <= (others => '0'); end if;
        end case;
      end if;
    end if;
    if r = '1' then sent <= (others => '0'); k <= (others => '0'); end if;
  end if; end process;
end architecture;
