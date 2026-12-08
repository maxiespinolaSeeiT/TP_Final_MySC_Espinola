--------------------------------------------------------------------------------
-- pwm_generator.vhd
-- Generador PWM con 3 frecuencias seleccionables y duty cycle variable
-- Top del IP "pwm_generator" (Vivado 2018.3)
--
-- Frecuencias (con CLK_FREQ = 125 MHz):
--   freq_sel = "01"  ->   1 kHz  (periodo = 125000 ciclos)   [tambien "00"]
--   freq_sel = "10"  ->  10 kHz  (periodo =  12500 ciclos)
--   freq_sel = "11"  -> 100 kHz  (periodo =   1250 ciclos)
--
-- duty_cycle : 0-100 (%). Valores > 100 se saturan a 100.
-- cfg_valid  : pulso de 1 ciclo. En ese ciclo se capturan freq_sel y
--              duty_cycle; la nueva configuracion se aplica 4 ciclos despues
--              (pipeline interno) reiniciando el contador. Entre pulsos,
--              freq_sel y duty_cycle pueden cambiar libremente.
-- rst        : sincrono, activo alto.
--
-- threshold = floor(period * duty / 100), calculado SIN division de 27 bits:
--   period = 100*q + r   ->   threshold = duty*q + floor(duty*r / 100)
-- (resultado exacto; q y r son constantes calculadas en elaboracion)
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity pwm_generator is
    generic (
        CLK_FREQ : integer := 125_000_000   -- Hz (debe ser >= 1 MHz y < ~1 GHz)
    );
    port (
        clk        : in  std_logic;
        rst        : in  std_logic;
        freq_sel   : in  std_logic_vector(1 downto 0);
        duty_cycle : in  std_logic_vector(6 downto 0);
        cfg_valid  : in  std_logic;
        pwm_out    : out std_logic;
        -- Debug (pueden quedar sin conectar)
        dbg_period : out std_logic_vector(19 downto 0);
        dbg_thresh : out std_logic_vector(19 downto 0);
        dbg_cnt    : out std_logic_vector(19 downto 0)
    );
end entity pwm_generator;

architecture rtl of pwm_generator is

    constant PERIOD_1K   : integer := CLK_FREQ / 1_000;
    constant PERIOD_10K  : integer := CLK_FREQ / 10_000;
    constant PERIOD_100K : integer := CLK_FREQ / 100_000;

    -- Registros activos del PWM
    signal period    : unsigned(19 downto 0) := to_unsigned(PERIOD_1K, 20);
    signal threshold : unsigned(19 downto 0) := to_unsigned(PERIOD_1K / 2, 20);
    signal counter   : unsigned(19 downto 0) := (others => '0');
    signal pwm_reg   : std_logic := '0';

    -- Pipeline de configuracion
    signal pipe     : std_logic_vector(3 downto 0) := (others => '0');
    signal freq_r   : std_logic_vector(1 downto 0) := "01";
    signal duty_r   : unsigned(6 downto 0)  := (others => '0');
    -- etapa 1
    signal per_s1   : unsigned(19 downto 0) := (others => '0');
    signal q_s1     : unsigned(13 downto 0) := (others => '0');
    signal r_s1     : unsigned(6 downto 0)  := (others => '0');
    signal duty_s1  : unsigned(6 downto 0)  := (others => '0');
    -- etapa 2
    signal per_s2   : unsigned(19 downto 0) := (others => '0');
    signal pq_s2    : unsigned(20 downto 0) := (others => '0');
    signal pr_s2    : unsigned(13 downto 0) := (others => '0');
    -- etapa 3
    signal per_s3   : unsigned(19 downto 0) := (others => '0');
    signal pq_s3    : unsigned(20 downto 0) := (others => '0');
    signal pr_s3    : unsigned(13 downto 0) := (others => '0');

begin

    assert PERIOD_1K < 1_048_576
        report "pwm_generator: CLK_FREQ demasiado alto para periodo de 20 bits"
        severity failure;
    assert PERIOD_100K >= 10
        report "pwm_generator: CLK_FREQ demasiado bajo para 100 kHz"
        severity failure;

    p_pwm: process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                pipe      <= (others => '0');
                freq_r    <= "01";
                duty_r    <= (others => '0');
                counter   <= (others => '0');
                period    <= to_unsigned(PERIOD_1K, 20);
                threshold <= to_unsigned(PERIOD_1K / 2, 20);
                pwm_reg   <= '0';
            else
                pipe <= pipe(2 downto 0) & cfg_valid;

                -- Etapa 0: captura de la configuracion
                if cfg_valid = '1' then
                    freq_r <= freq_sel;
                    if unsigned(duty_cycle) > 100 then
                        duty_r <= to_unsigned(100, 7);
                    else
                        duty_r <= unsigned(duty_cycle);
                    end if;
                end if;

                -- Etapa 1: periodo y su descomposicion period = 100*q + r
                duty_s1 <= duty_r;
                case freq_r is
                    when "10" =>
                        per_s1 <= to_unsigned(PERIOD_10K, 20);
                        q_s1   <= to_unsigned(PERIOD_10K / 100, 14);
                        r_s1   <= to_unsigned(PERIOD_10K mod 100, 7);
                    when "11" =>
                        per_s1 <= to_unsigned(PERIOD_100K, 20);
                        q_s1   <= to_unsigned(PERIOD_100K / 100, 14);
                        r_s1   <= to_unsigned(PERIOD_100K mod 100, 7);
                    when others =>
                        per_s1 <= to_unsigned(PERIOD_1K, 20);
                        q_s1   <= to_unsigned(PERIOD_1K / 100, 14);
                        r_s1   <= to_unsigned(PERIOD_1K mod 100, 7);
                end case;

                -- Etapa 2: productos pequenos
                per_s2 <= per_s1;
                pq_s2  <= q_s1 * duty_s1;      -- 14x7 -> 21 bits
                pr_s2  <= r_s1 * duty_s1;      --  7x7 -> 14 bits

                -- Etapa 3: division por 100 del resto (14 bits, barata)
                per_s3 <= per_s2;
                pq_s3  <= pq_s2;
                pr_s3  <= pr_s2 / 100;

                -- Etapa 4: aplicar configuracion / contador PWM
                if pipe(3) = '1' then
                    period    <= per_s3;
                    threshold <= resize(pq_s3, 20) + resize(pr_s3, 20);
                    counter   <= (others => '0');
                elsif counter >= period - 1 then
                    counter <= (others => '0');
                else
                    counter <= counter + 1;
                end if;

                -- Salida registrada
                if counter < threshold then
                    pwm_reg <= '1';
                else
                    pwm_reg <= '0';
                end if;
            end if;
        end if;
    end process p_pwm;

    pwm_out    <= pwm_reg;
    dbg_period <= std_logic_vector(period);
    dbg_thresh <= std_logic_vector(threshold);
    dbg_cnt    <= std_logic_vector(counter);

end architecture rtl;
