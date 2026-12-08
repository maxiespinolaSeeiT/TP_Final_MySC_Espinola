-- tb_pwm_generator.vhd : testbench autoverificable del pwm_generator (CLK = 100 MHz)
--  * 3 frecuencias x 101 duty (0..100): compara period / threshold con el valor exacto
--  * saturacion de duty > 100
--  * medicion de ciclos en alto en una ventana de un periodo completo
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
entity tb_pwm_generator is end;
architecture sim of tb_pwm_generator is
  constant CLK_HZ : integer := 100_000_000;
  signal clk : std_logic := '0';
  signal rst, cfg_valid, pwm_out : std_logic := '0';
  signal freq_sel : std_logic_vector(1 downto 0) := "01";
  signal duty : std_logic_vector(6 downto 0) := (others => '0');
  signal dp, dt, dc : std_logic_vector(19 downto 0);
  type int_arr is array (1 to 3) of integer;
  constant PER : int_arr := (CLK_HZ/1_000, CLK_HZ/10_000, CLK_HZ/100_000);
  signal done : boolean := false;
begin
  clk <= not clk after 5 ns when not done else clk;
  dut: entity work.pwm_generator generic map (CLK_FREQ => CLK_HZ)
    port map (clk, rst, freq_sel, duty, cfg_valid, pwm_out, dp, dt, dc);
  process
    variable e, hi, errs : integer := 0;
    procedure cfg(f : integer; d : integer) is
    begin
      freq_sel <= std_logic_vector(to_unsigned(f, 2));
      duty <= std_logic_vector(to_unsigned(d, 7));
      cfg_valid <= '1';
      wait until rising_edge(clk);
      cfg_valid <= '0';
      for i in 1 to 8 loop wait until rising_edge(clk); end loop;
    end procedure;
  begin
    rst <= '1'; for i in 1 to 5 loop wait until rising_edge(clk); end loop; rst <= '0';
    for i in 1 to 5 loop wait until rising_edge(clk); end loop;
    -- escenario de demostracion (capturas): defecto 1 kHz/50% -> 100 kHz/25% -> 10 kHz/75%
    for i in 1 to 20 loop wait until rising_edge(clk); end loop;
    cfg(3, 25);  for i in 1 to 3000 loop wait until rising_edge(clk); end loop;
    cfg(2, 75);  for i in 1 to 14000 loop wait until rising_edge(clk); end loop;
    -- barrido exhaustivo
    for f in 1 to 3 loop
      for d in 0 to 100 loop
        cfg(f, d);
        e := PER(f) * d / 100;
        if unsigned(dt) /= e or unsigned(dp) /= PER(f) then
          errs := errs + 1;
          report "MISMATCH f=" & integer'image(f) & " d=" & integer'image(d) &
                 " thr=" & integer'image(to_integer(unsigned(dt))) & " exp=" & integer'image(e) severity error;
        end if;
      end loop;
    end loop;
    report "barrido 3 frecuencias x 101 duty (303 casos): errores=" & integer'image(errs);
    cfg(1, 127);
    assert unsigned(dt) = PER(1) report "saturacion duty>100 fallo" severity error;
    report "duty=127 -> threshold=" & integer'image(to_integer(unsigned(dt))) & " (saturado a period=" & integer'image(PER(1)) & ")";
    cfg(3, 25);
    wait until dc = x"00000";
    hi := 0;
    for i in 1 to PER(3) loop wait until rising_edge(clk); if pwm_out = '1' then hi := hi + 1; end if; end loop;
    report "100 kHz duty 25: ciclos en alto = " & integer'image(hi) & " (esperado " & integer'image(PER(3)*25/100) & ")";
    assert hi = PER(3)*25/100 report "duty medido incorrecto" severity error;
    cfg(2, 75);
    wait until dc = x"00000";
    hi := 0;
    for i in 1 to PER(2) loop wait until rising_edge(clk); if pwm_out = '1' then hi := hi + 1; end if; end loop;
    report "10 kHz duty 75: ciclos en alto = " & integer'image(hi) & " (esperado " & integer'image(PER(2)*75/100) & ")";
    assert hi = PER(2)*75/100 report "duty medido incorrecto" severity error;
    report "TB_PWM_GENERATOR FIN, errores=" & integer'image(errs);
    done <= true; wait;
  end process;
end architecture;
