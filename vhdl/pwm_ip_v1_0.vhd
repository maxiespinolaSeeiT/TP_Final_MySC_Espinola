library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity pwm_ip_v1_0 is
	generic (
		-- Users to add parameters here
		-- Frecuencia (Hz) del reloj s00_axi_aclk. Debe coincidir con la real
		-- (p.ej. FCLK_CLK0 del PS). Rango valido: 1 MHz .. ~1 GHz.
		CLK_FREQ		: integer	:= 100_000_000;
		-- User parameters ends
		-- Do not modify the parameters beyond this line


		-- Parameters of Axi Slave Bus Interface S00_AXI
		C_S00_AXI_DATA_WIDTH	: integer	:= 32;
		C_S00_AXI_ADDR_WIDTH	: integer	:= 4
	);
	port (
		-- Users to add ports here
		pwm_out		: out std_logic;
		-- User ports ends
		-- Do not modify the ports beyond this line


		-- Ports of Axi Slave Bus Interface S00_AXI
		s00_axi_aclk	: in std_logic;
		s00_axi_aresetn	: in std_logic;
		s00_axi_awaddr	: in std_logic_vector(C_S00_AXI_ADDR_WIDTH-1 downto 0);
		s00_axi_awprot	: in std_logic_vector(2 downto 0);
		s00_axi_awvalid	: in std_logic;
		s00_axi_awready	: out std_logic;
		s00_axi_wdata	: in std_logic_vector(C_S00_AXI_DATA_WIDTH-1 downto 0);
		s00_axi_wstrb	: in std_logic_vector((C_S00_AXI_DATA_WIDTH/8)-1 downto 0);
		s00_axi_wvalid	: in std_logic;
		s00_axi_wready	: out std_logic;
		s00_axi_bresp	: out std_logic_vector(1 downto 0);
		s00_axi_bvalid	: out std_logic;
		s00_axi_bready	: in std_logic;
		s00_axi_araddr	: in std_logic_vector(C_S00_AXI_ADDR_WIDTH-1 downto 0);
		s00_axi_arprot	: in std_logic_vector(2 downto 0);
		s00_axi_arvalid	: in std_logic;
		s00_axi_arready	: out std_logic;
		s00_axi_rdata	: out std_logic_vector(C_S00_AXI_DATA_WIDTH-1 downto 0);
		s00_axi_rresp	: out std_logic_vector(1 downto 0);
		s00_axi_rvalid	: out std_logic;
		s00_axi_rready	: in std_logic
	);
end pwm_ip_v1_0;

architecture arch_imp of pwm_ip_v1_0 is

	-- component declaration
	component pwm_ip_v1_0_S00_AXI is
		generic (
		C_S_AXI_DATA_WIDTH	: integer	:= 32;
		C_S_AXI_ADDR_WIDTH	: integer	:= 4
		);
		port (
		-- Puertos de usuario
		freq_sel_o	: out std_logic_vector(1 downto 0);
		duty_o		: out std_logic_vector(6 downto 0);

		S_AXI_ACLK	: in std_logic;
		S_AXI_ARESETN	: in std_logic;
		S_AXI_AWADDR	: in std_logic_vector(C_S_AXI_ADDR_WIDTH-1 downto 0);
		S_AXI_AWPROT	: in std_logic_vector(2 downto 0);
		S_AXI_AWVALID	: in std_logic;
		S_AXI_AWREADY	: out std_logic;
		S_AXI_WDATA	: in std_logic_vector(C_S_AXI_DATA_WIDTH-1 downto 0);
		S_AXI_WSTRB	: in std_logic_vector((C_S_AXI_DATA_WIDTH/8)-1 downto 0);
		S_AXI_WVALID	: in std_logic;
		S_AXI_WREADY	: out std_logic;
		S_AXI_BRESP	: out std_logic_vector(1 downto 0);
		S_AXI_BVALID	: out std_logic;
		S_AXI_BREADY	: in std_logic;
		S_AXI_ARADDR	: in std_logic_vector(C_S_AXI_ADDR_WIDTH-1 downto 0);
		S_AXI_ARPROT	: in std_logic_vector(2 downto 0);
		S_AXI_ARVALID	: in std_logic;
		S_AXI_ARREADY	: out std_logic;
		S_AXI_RDATA	: out std_logic_vector(C_S_AXI_DATA_WIDTH-1 downto 0);
		S_AXI_RRESP	: out std_logic_vector(1 downto 0);
		S_AXI_RVALID	: out std_logic;
		S_AXI_RREADY	: in std_logic
		);
	end component pwm_ip_v1_0_S00_AXI;

	-- Senales del PWM
	signal rst_i      : std_logic;
	signal freq_reg   : std_logic_vector(1 downto 0);
	signal duty_reg   : std_logic_vector(6 downto 0);
	signal freq_d     : std_logic_vector(1 downto 0);
	signal duty_d     : std_logic_vector(6 downto 0);
	signal cfg_valid  : std_logic := '0';

begin

-- Instantiation of Axi Bus Interface S00_AXI
pwm_ip_v1_0_S00_AXI_inst : pwm_ip_v1_0_S00_AXI
	generic map (
		C_S_AXI_DATA_WIDTH	=> C_S00_AXI_DATA_WIDTH,
		C_S_AXI_ADDR_WIDTH	=> C_S00_AXI_ADDR_WIDTH
	)
	port map (
		freq_sel_o	=> freq_reg,     -- <-- ESTAS DOS LINEAS FALTABAN
		duty_o		=> duty_reg,     -- <-- ESTAS DOS LINEAS FALTABAN
		S_AXI_ACLK	=> s00_axi_aclk,
		S_AXI_ARESETN	=> s00_axi_aresetn,
		S_AXI_AWADDR	=> s00_axi_awaddr,
		S_AXI_AWPROT	=> s00_axi_awprot,
		S_AXI_AWVALID	=> s00_axi_awvalid,
		S_AXI_AWREADY	=> s00_axi_awready,
		S_AXI_WDATA	=> s00_axi_wdata,
		S_AXI_WSTRB	=> s00_axi_wstrb,
		S_AXI_WVALID	=> s00_axi_wvalid,
		S_AXI_WREADY	=> s00_axi_wready,
		S_AXI_BRESP	=> s00_axi_bresp,
		S_AXI_BVALID	=> s00_axi_bvalid,
		S_AXI_BREADY	=> s00_axi_bready,
		S_AXI_ARADDR	=> s00_axi_araddr,
		S_AXI_ARPROT	=> s00_axi_arprot,
		S_AXI_ARVALID	=> s00_axi_arvalid,
		S_AXI_ARREADY	=> s00_axi_arready,
		S_AXI_RDATA	=> s00_axi_rdata,
		S_AXI_RRESP	=> s00_axi_rresp,
		S_AXI_RVALID	=> s00_axi_rvalid,
		S_AXI_RREADY	=> s00_axi_rready
	);

	-- Add user logic here

	rst_i <= not s00_axi_aresetn;   -- el generador usa reset activo alto

	-- Genera cfg_valid (pulso de 1 ciclo) cuando cambia FREQ o DUTY
	p_cfg: process (s00_axi_aclk)
	begin
		if rising_edge(s00_axi_aclk) then
			freq_d <= freq_reg;
			duty_d <= duty_reg;
			if s00_axi_aresetn = '0' then
				cfg_valid <= '0';
			elsif (freq_reg /= freq_d) or (duty_reg /= duty_d) then
				cfg_valid <= '1';
			else
				cfg_valid <= '0';
			end if;
		end if;
	end process;

	u_pwm : entity work.pwm_generator
		generic map (
			CLK_FREQ => CLK_FREQ
		)
		port map (
			clk        => s00_axi_aclk,
			rst        => rst_i,
			freq_sel   => freq_reg,
			duty_cycle => duty_reg,
			cfg_valid  => cfg_valid,
			pwm_out    => pwm_out,
			dbg_period => open,
			dbg_thresh => open,
			dbg_cnt    => open
		);

	-- User logic ends

end arch_imp;
