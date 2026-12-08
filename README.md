# TP Final – Microarquitecturas y Softcores
## IP Core generador PWM con interfaz AXI4-Lite en Zynq-7000 (Arty Z7-10)

| | |
|---|---|
| **Alumno** | Espínola Maximiliano Ariel - SIU e2603 |
| **Materia** | Microarquitecturas y Softcores – Especialización en Sistemas Embebidos |
| **Plataforma** | Digilent Arty Z7-10 (Zynq xc7z010clg400-1) |
| **Herramientas** | Vivado / SDK 2018.3 · GHDL 4.1 (simulación) |
| **Fecha** | 08/12/2026 |

---

## 1. Resumen (req. 8a)

Se implementó un **IP Core generador de PWM** en VHDL, con frecuencia seleccionable (**1 kHz, 10 kHz o 100 kHz**) y **duty cycle de 0 a 100 %** en pasos de 1 %. El IP se conecta al procesador **Cortex-A9** del Zynq a través de un bus **AXI4-Lite** (periférico esclavo con 4 registros de 32 bits).

Una aplicación en C (SDK, *standalone*) corre en el Cortex-A9 y actúa de **controlador**: recibe comandos ASCII por la UART de consola del PS (`F1`, `F2`, `F3`, `D<N>`, `?`), los valida y los transfiere al IP escribiendo sus registros por AXI. La salida `pwm_out` se lleva a un pin del Pmod y, para depuración, a un **ILA** conectado dentro de la PL.

### Resultados principales
- Frecuencia y duty configurables en tiempo de ejecución desde C, sin resintetizar.
- Duty **exacto** (sin división de 27 bits): `threshold = floor(period · duty / 100)`.
- Reconfiguración en **8 ciclos de reloj (80 ns)** desde que arranca la escritura AXI (medido en simulación).
- Verificado por simulación (3 testbenches autoverificables, 0 errores) y en hardware con el ILA.

---

## 2. Arquitectura del sistema

![Diagrama en bloques del sistema](doc/figures/fig_bloques_sistema.png)

| Bloque | Origen | Función |
|---|---|---|
| `processing_system7_0` | IP Xilinx | Cortex-A9 (650 MHz), UART0 (MIO 14..15, 115200 baud), `M_AXI_GP0`, `FCLK_CLK0` = **100 MHz** |
| `ps7_0_axi_periph` | IP Xilinx | AXI Interconnect entre `M_AXI_GP0` y el IP |
| `rst_ps7_0_100M` | IP Xilinx | Processor System Reset (genera `aresetn`, activo bajo) |
| **`pwm_ip_0`** | **Propio** | **IP PWM: esclavo AXI4-Lite + `pwm_generator`** (base `0x43C00000`, rango 64 KB) |
| `ila_0` | IP Xilinx | ILA nativo, 1 probe (`pwm_out`), profundidad 131072 muestras (≈ 1,31 ms a 100 MHz) |

**Bloques de terceros (req. 3):** PS7, AXI Interconnect, Processor System Reset e ILA son IP del catálogo de Xilinx. La estructura del esclavo AXI4-Lite (`pwm_ip_v1_0_S00_AXI.vhd`) proviene de la plantilla que genera el asistente *Create and Package New IP* de Vivado, con tres modificaciones mínimas (puertos `freq_sel_o`/`duty_o`, valores de reset de los registros y asignación de esas salidas). El resto del VHDL (`pwm_generator.vhd`, la lógica de usuario de `pwm_ip_v1_0.vhd`) es propio.

### Reloj y reset
Todo el IP trabaja con `s00_axi_aclk` (= `FCLK_CLK0`, 100 MHz). El reset es `s00_axi_aresetn` (activo bajo); dentro del IP se invierte para el generador. El parámetro `CLK_FREQ` del IP (por defecto 100 000 000) **debe coincidir con la frecuencia real del reloj**: de él se derivan los períodos del PWM.

---

## 3. Diseño del IP

![Diagrama en bloques interno del IP](doc/figures/fig_bloques_ip.png)

### 3.1 `pwm_ip_v1_0.vhd` (top del IP)
- Instancia el esclavo AXI `pwm_ip_v1_0_S00_AXI` y el `pwm_generator`.
- Proceso `p_cfg`: guarda una copia retardada de `freq_reg` y `duty_reg`; cuando alguno **cambia**, emite `cfg_valid` durante **un ciclo**. Así el software solo escribe el registro y el generador se reconfigura solo (no hay bit de "aplicar").
- Genéricos: `CLK_FREQ` (Hz), `C_S00_AXI_DATA_WIDTH` = 32, `C_S00_AXI_ADDR_WIDTH` = 4.
- Puertos de usuario: `pwm_out`. Resto: interfaz `S00_AXI` (clock, reset, canales AW/W/B/AR/R).

### 3.2 `pwm_ip_v1_0_S00_AXI.vhd` (esclavo AXI4-Lite)
Plantilla del asistente de Vivado con 4 registros de 32 bits, `WSTRB` por byte y respuesta `OKAY`. Modificaciones:
1. Puertos de usuario `freq_sel_o(1:0)` y `duty_o(6:0)`.
2. Valores de reset: `slv_reg0 = 1` (1 kHz) y `slv_reg1 = 50` (50 %), **solo dentro del proceso de escritura**.
3. `freq_sel_o <= slv_reg0(1 downto 0)` y `duty_o <= slv_reg1(6 downto 0)`.

### 3.3 `pwm_generator.vhd`
Contador de 20 bits que cuenta de `0` a `period-1`; la salida está en alto mientras `counter < threshold`. Los valores `period` y `threshold` se actualizan por un **pipeline de configuración de 5 etapas** (se dispara con `cfg_valid`):

| Etapa | Operación |
|---|---|
| 0 | Captura `freq_sel` y `duty_cycle` (si `duty > 100` se satura a 100) |
| 1 | Elige `period` según la frecuencia y lo descompone: `period = 100·q + r` (constantes calculadas en elaboración) |
| 2 | Productos pequeños: `pq = q·duty`, `pr = r·duty` |
| 3 | `pr / 100` (división de 14 bits, barata) |
| 4 | `period ← per`, `threshold ← pq + pr/100`, `counter ← 0` |

**Por qué es exacto:** `period·duty/100 = duty·q + duty·r/100`, y `duty·q` es entero, por lo que `floor(period·duty/100) = duty·q + floor(duty·r/100)`. Con esto se evita una división de 27 bits en un solo ciclo (problema de timing a alta frecuencia de reloj).

Períodos con `CLK_FREQ = 100 MHz`:

| `freq_sel` | Frecuencia | `period` (ciclos) | Ciclos por 1 % de duty |
|---|---|---|---|
| `01` (y `00`) | 1 kHz | 100 000 | 1000 |
| `10` | 10 kHz | 10 000 | 100 |
| `11` | 100 kHz | 1 000 | 10 |

Aserciones de elaboración: `CLK_FREQ` demasiado alto (período de 1 kHz ≥ 2²⁰) o demasiado bajo (período de 100 kHz < 10 ciclos) detienen la compilación.

---

## 4. Mapa de registros

Base: `0x43C00000` (`XPAR_PWM_IP_0_S00_AXI_BASEADDR`).

| Offset | Registro | Bits | Acceso | Reset | Descripción |
|---|---|---|---|---|---|
| `0x00` | FREQ | [1:0] | R/W | 1 | `1` = 1 kHz, `2` = 10 kHz, `3` = 100 kHz. `0` se interpreta como 1 kHz. Los bits [31:2] se almacenan pero se ignoran. |
| `0x04` | DUTY | [6:0] | R/W | 50 | Duty cycle 0–100 %. Valores > 100 se saturan a 100 en el generador (la lectura devuelve el valor escrito). Bits [31:7] ignorados. |
| `0x08` | — | [31:0] | R/W | 0 | Sin función (reservado para ampliaciones) |
| `0x0C` | — | [31:0] | R/W | 0 | Sin función (reservado para ampliaciones) |

**Comportamiento al reconfigurar:** al aplicarse una configuración el contador se reinicia, por lo que el período en curso se trunca. FREQ y DUTY se escriben por separado, así que cambiar ambos produce dos reconfiguraciones consecutivas (microsegundos de diferencia a nivel de software).

---

## 5. Aplicación en C

Archivo: `c/main.c` (Zynq-7000, SDK 2018.3, *standalone*). Recibe caracteres por la UART de consola del PS (`STDIN_BASEADDRESS` = PS UART0, 115200 8N1), arma una línea hasta CR/LF y la interpreta.

| Comando | Acción | Respuesta |
|---|---|---|
| `F1` / `F2` / `F3` | Escribe `1` / `2` / `3` en FREQ (1 / 10 / 100 kHz) | `OK` |
| `D<N>` (N = 0..100) | Escribe N en DUTY | `OK` |
| `?` | Lee FREQ y DUTY | `F=<n> D=<n>` |
| cualquier otro / fuera de rango | — | `ERR` |

- Cada comando termina con Enter (CR o LF); las líneas vacías se ignoran; mayúsculas/minúsculas indistintas; *backspace* borra; máximo 16 caracteres por línea.
- **Verificación por lectura:** tras cada escritura se relee el registro; solo se responde `OK` si el IP devuelve el valor escrito. Así `OK` confirma que el dato llegó por AXI.
- Acceso al IP con `Xil_Out32` / `Xil_In32` sobre `XPAR_PWM_IP_0_S00_AXI_BASEADDR`.

Ejemplo de sesión 
![Captura terminal](doc/figures/terminal_pwm.png)

