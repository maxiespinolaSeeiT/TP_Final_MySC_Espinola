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

## 5. Aplicación en C (req. 7)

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

Ejemplo de sesión (formato de la terminal; ⚠ reemplazar por la captura real):

```
--- Controlador PWM por UART ---
Comandos: F1 F2 F3 (1/10/100 kHz), D0..D100 (duty), ? (estado)
Estado inicial: F=1 D=50
F3
OK
D25
OK
?
F=3 D=25
D101
ERR
```

---

## 6. Verificación por simulación (req. 4 y 5, 8c)

Herramienta: **GHDL 4.1.0** (VHDL-93), testbenches autoverificables con `assert`/`report`. Se simulan todos los componentes del bloque y el bloque principal. Ejecución: `cd sim && sh run_sim.sh` (los resultados quedan en `sim/log_*.txt`). Los mismos archivos pueden agregarse al conjunto *Simulation Sources* de Vivado.

| Testbench | Unidad bajo prueba | Qué verifica | Resultado |
|---|---|---|---|
| `tb_s00_axi.vhd` | `pwm_ip_v1_0_S00_AXI` | Valores de reset, escritura/lectura de REG0..REG3, `WSTRB` por byte, respuestas `OKAY`, salidas `freq_sel_o`/`duty_o`, reset en medio de la operación (17 verificaciones) | 0 errores |
| `tb_pwm_generator.vhd` | `pwm_generator` | Barrido de 3 frecuencias × 101 duty (303 casos): `period` y `threshold` exactos; saturación de duty = 127; ciclos en alto medidos en un período completo (250 de 1000 a 100 kHz/25 %; 7500 de 10 000 a 10 kHz/75 %) | 0 errores |
| `tb_pwm_ip.vhd` | `pwm_ip_v1_0` (IP completo) | Lectura de reset por AXI; escrituras AXI de FREQ/DUTY; medición de período y ciclos en alto de `pwm_out`: 1 kHz/50 % (100 000/50 000), 100 kHz/50 % y 25 % (1000/500 y 1000/250), 10 kHz/75 % (10 000/7500) | 0 errores |

### 6.1 Esclavo AXI4-Lite
![Simulación del esclavo AXI](doc/figures/fig_sim_s00_axi.png)

Cada escritura completa el *handshake* AW/W → B en pocos ciclos; `freq_sel_o` cambia de `1` a `3` cuando se escribe REG0 = 3, y las lecturas devuelven lo escrito.

### 6.2 Generador PWM
![Simulación del generador](doc/figures/fig_sim_generator.png)

Arriba: un pulso de `cfg_valid` recorre el pipeline (`pipe` = 1, 2, 4, 8) y a los **5 ciclos (50 ns)** `period` y `threshold` toman los valores nuevos (1000 y 250) y el contador se reinicia. Abajo: pasaje de 1 kHz/50 % → 100 kHz/25 % → 10 kHz/75 %.

### 6.3 IP completo
![Simulación del IP completo](doc/figures/fig_sim_ip.png)

Tiempos medidos desde que se activa `awvalid` en la escritura de FREQ = 3: el registro se actualiza a los 20 ns, `cfg_valid` aparece a los 30 ns y `period`/`threshold` cambian a los **80 ns (8 ciclos)**. Abajo, la salida `pwm_out` en los tres regímenes ensayados (duty medido: 50 %, 25 %, 75 %).

---

## 7. Síntesis e implementación (req. 6, 8d)

Flujo: *Run Synthesis → Run Implementation → Generate Bitstream* sobre `design_1_wrapper` (incluye PS, interconnect, reset, `pwm_ip_0` e ILA). La salida `pwm_out` se asigna a un pin del Pmod mediante `pwm.xdc`. Archivo de configuración generado: `design_1_wrapper.bit`.

### 7.1 Utilización de recursos
⚠ COMPLETAR con el reporte de Vivado: *Open Implemented Design → Report Utilization* (o Tcl: `report_utilization -hierarchical -file util.txt`). Completar la tabla con el total del diseño y con la jerarquía `pwm_ip_0`.

| Recurso | Disponible (xc7z010) | Total diseño | Solo `pwm_ip_0` |
|---|---|---|---|
| LUT | 17 600 | ⚠ | ⚠ |
| FF | 35 200 | ⚠ | ⚠ |
| BRAM (36 Kb) | 60 | ⚠ (el ILA usa BRAM) | ⚠ |
| DSP48 | 80 | ⚠ | ⚠ |

### 7.2 Timing
⚠ COMPLETAR: *Report Timing Summary* → WNS / TNS / WHS a 100 MHz.

---

## 8. Validación en hardware (req. 9)

Procedimiento: *File → Export → Export Hardware* (con bitstream) → SDK → *Xilinx → Program FPGA* → *Run As → Launch on Hardware*. Terminal serie a 115200 8N1; en Vivado, *Hardware Manager* con el archivo `.ltx` del ILA y disparo por flanco de subida o *Trigger Immediate*, **después** de enviar el comando.

Valores esperados en el ILA (reloj 100 MHz, 1 muestra = 10 ns):

| Comando | Período esperado | Tiempo en alto esperado |
|---|---|---|
| (reset) F=1, D=50 | 100 000 muestras (1 kHz) | 50 000 |
| `F3` (D=50) | 1000 muestras (100 kHz) | 500 |
| `F3` + `D25` | 1000 muestras | 250 |
| `F2` + `D75` | 10 000 muestras (10 kHz) | 7500 |
| `F1` + `D10` | 100 000 muestras | 10 000 |

⚠ COMPLETAR con las capturas reales:
- Captura de la terminal serie con una sesión de comandos.
- Captura del ILA para cada frecuencia (y al menos dos valores de duty), con marcadores que muestren período y tiempo en alto.
- (Opcional) foto del montaje con osciloscopio / analizador lógico en el pin del Pmod.

---

## 9. Cómo reproducir

1. **IP:** *Tools → Create and Package New IP → AXI4 peripheral* (4 registros, AXI4-Lite esclavo). Reemplazar las fuentes por las de `vhdl/`, agregar `pwm_generator.vhd`, *Merge changes* en File Groups / Customization Parameters / Ports and Interfaces y *Re-Package IP*.
2. **Block Design:** PS7 (UART0 en MIO 14..15, `FCLK_CLK0` = 100 MHz, `M_AXI_GP0`), `pwm_ip_0`, ILA (1 probe, Native). *Run Connection Automation*; *Make External* en `pwm_out`; XDC con el pin del Pmod. Verificar que `CLK_FREQ` = 100 000 000.
3. **Bitstream** → *Export Hardware* → **SDK**: aplicación *Hello World* standalone, reemplazar `helloworld.c` por `c/main.c`.
4. **Programar** FPGA y ejecutar; abrir la terminal serie y enviar comandos.

---

## 10. Limitaciones y posibles mejoras

- Solo tres frecuencias fijas; `CLK_FREQ` es un parámetro manual (no se deriva solo del reloj del Block Design).
- La reconfiguración trunca el período en curso (aceptable para esta aplicación; se podría sincronizar al fin de período).
- FREQ y DUTY se aplican por separado; un registro de control con bit de "aplicar" permitiría cambiar ambos de forma atómica.
- Los registros `0x08` y `0x0C` están libres: candidatos para un registro de estado/lectura del período y un bit de habilitación.
- Posibles extensiones: más frecuencias o período configurable, interrupción, driver en C propio (`pwm_ip.h`).

---

## 11. Cumplimiento del enunciado

| # | Requisito | Estado / dónde |
|---|---|---|
| 1 | Bloque que implementa parte del TFC (consensuado con el docente) | ⚠ Completar relación con el TFC y confirmar con el docente |
| 2 | HDL: VHDL | `vhdl/` |
| 3 | Bloques de terceros (impactan la nota) | Solo IP de catálogo Xilinx + plantilla AXI4-Lite del asistente (sección 2) |
| 4 | Simular todos los componentes | `tb_s00_axi`, `tb_pwm_generator` (sección 6) |
| 5 | Simular el bloque principal | `tb_pwm_ip` (sección 6.3) |
| 6 | Sintetizar, implementar y generar `.bit` | Sección 7 (⚠ completar recursos/timing) |
| 7 | Aplicación C para transferir datos micro ↔ core | `c/main.c` (sección 5) |
| 8 | Documento: a) explicación, b) diagramas, c) simulaciones, d) recursos | Este documento (⚠ completar tabla de recursos y capturas de hardware) |
| 9 | Configurar la FPGA y validar | Sección 8 (⚠ insertar capturas) |
| 10 | Presentación de 10 minutos | ⚠ Pendiente |

### Entregables
1. **Documento PDF** (este `.md` exportado, p. ej. `pandoc README.md -o informe.pdf` o desde VS Code).
2. **Código VHDL** (sin archivos generados por las herramientas): `vhdl/pwm_generator.vhd`, `vhdl/pwm_ip_v1_0.vhd`, `vhdl/pwm_ip_v1_0_S00_AXI.vhd` y los testbenches de `sim/`.
3. **Código C:** `c/main.c`.
4. **Presentación:** ⚠ pendiente.

> No se incluyen `design_1_pwm_ip_0_0.vhd` ni el resto de archivos de `*.srcs`, `*.runs` o `ipshared`: son generados por Vivado.
