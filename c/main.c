/******************************************************************************
 * main.c  -  Controlador UART -> AXI para el IP PWM_ip   (Zynq-7000, SDK 2018.3)
 *
 * Recibe comandos ASCII por la UART de consola del PS (stdin/stdout del BSP,
 * 115200 8N1 por defecto) y los traduce a escrituras AXI en el IP PWM.
 *
 * Protocolo (cada comando termina con CR o LF; se ignoran lineas vacias):
 *
 *   F1<Enter>   -> 1 kHz
 *   F2<Enter>   -> 10 kHz
 *   F3<Enter>   -> 100 kHz
 *   D<N><Enter> -> duty cycle, N = 0..100 (1 a 3 digitos), p.ej. D75
 *   ?<Enter>    -> consulta: responde "F=<n> D=<n>" (lee los registros del IP)
 *
 *   Respuesta: "OK\r\n" si el comando es valido y el IP confirma el valor
 *              (se relee el registro), "ERR\r\n" en caso contrario.
 *              Mayusculas/minusculas indistintas. Backspace borra.
 *
 * Mapa de registros del IP (offset desde la direccion base):
 *   0x00  FREQ  [1:0]  1 = 1 kHz, 2 = 10 kHz, 3 = 100 kHz
 *   0x04  DUTY  [6:0]  0..100
 ******************************************************************************/
#include <ctype.h>
#include "xil_types.h"
#include "xil_io.h"
#include "xil_printf.h"
#include "xparameters.h"
#include "xuartps_hw.h"

/* ------------------------------ Configuracion ----------------------------- */

/* Direccion base del IP */
#ifndef PWM_BASEADDR
#define PWM_BASEADDR    XPAR_PWM_IP_0_S00_AXI_BASEADDR
#endif

/* UART por la que se reciben los comandos (por defecto la de stdin del BSP). */
#ifndef UART_BASEADDR
#define UART_BASEADDR   STDIN_BASEADDRESS
#endif

#define PWM_REG_FREQ    0x00U
#define PWM_REG_DUTY    0x04U

#define DUTY_MAX        100U
#define LINE_MAX_LEN    16U      /* largo maximo de una linea de comando */
#define ECHO_INPUT      0        /* 1 = devolver cada caracter recibido  */

/* ------------------------------ Acceso al IP ------------------------------ */

static void pwm_write(u32 offset, u32 value)
{
    Xil_Out32(PWM_BASEADDR + offset, value);
}

static u32 pwm_read(u32 offset)
{
    return Xil_In32(PWM_BASEADDR + offset);
}

/* Escribe y relee; devuelve 1 si el IP devuelve lo escrito. */
static int pwm_write_verified(u32 offset, u32 value)
{
    pwm_write(offset, value);
    return (pwm_read(offset) == value);
}

/* ------------------------------ Parser de linea --------------------------- */

typedef enum { RES_NONE, RES_OK, RES_ERR, RES_QUERY } result_t;

static result_t process_line(const char *s)
{
    u32 n;
    int i;

    if (s[0] == '\0') {
        return RES_NONE;                              /* linea vacia */
    }

    if (s[0] == '?' && s[1] == '\0') {
        return RES_QUERY;
    }

    if (s[0] == 'F') {                                /* F1 / F2 / F3 */
        if (s[1] >= '1' && s[1] <= '3' && s[2] == '\0') {
            return pwm_write_verified(PWM_REG_FREQ, (u32)(s[1] - '0'))
                   ? RES_OK : RES_ERR;
        }
        return RES_ERR;
    }

    if (s[0] == 'D') {                                /* D0 .. D100 */
        n = 0;
        for (i = 1; s[i] != '\0'; i++) {
            if (s[i] < '0' || s[i] > '9' || i > 3) {  /* max 3 digitos */
                return RES_ERR;
            }
            n = n * 10U + (u32)(s[i] - '0');
        }
        if (i == 1 || n > DUTY_MAX) {                 /* sin digitos o > 100 */
            return RES_ERR;
        }
        return pwm_write_verified(PWM_REG_DUTY, n) ? RES_OK : RES_ERR;
    }

    return RES_ERR;
}

static void send_result(result_t r)
{
    switch (r) {
    case RES_OK:
        xil_printf("OK\r\n");
        break;
    case RES_ERR:
        xil_printf("ERR\r\n");
        break;
    case RES_QUERY:
        xil_printf("F=%d D=%d\r\n",
                   (int)pwm_read(PWM_REG_FREQ), (int)pwm_read(PWM_REG_DUTY));
        break;
    default:
        break;
    }
}

/* ------------------------- Recepción caracter a caracter ------------------ */

static char     line_buf[LINE_MAX_LEN + 1U];
static unsigned line_len  = 0;
static int      line_over = 0;      /* la linea excedió LINE_MAX_LEN */

static void on_char(u8 c)
{
#if ECHO_INPUT
    xil_printf("%c", c);
#endif

    if (c == '\r' || c == '\n') {
        if (line_over) {
            send_result(RES_ERR);
        } else {
            line_buf[line_len] = '\0';
            send_result(process_line(line_buf));
        }
        line_len  = 0;
        line_over = 0;
    } else if (c == 0x08 || c == 0x7F) {              /* backspace / DEL */
        if (line_len > 0) {
            line_len--;
        }
    } else if (line_len < LINE_MAX_LEN) {
        line_buf[line_len++] = (char)toupper((int)c);
    } else {
        line_over = 1;
    }
}

/* ---------------------------------- main ---------------------------------- */

int main(void)
{
	xil_printf("\r\n");
	xil_printf("============================================================\r\n");
	xil_printf("                                                            \r\n");
	xil_printf("              CONTROL PWM - FPGA / ZYNQ-7000               \r\n");
	xil_printf("                                                            \r\n");
	xil_printf("============================================================\r\n");
	xil_printf("  CARRERA : Especialización en Sistemas Embebidos          \r\n");
	xil_printf("            LSE - FIUBA                                    \r\n");
	xil_printf("  MATERIA : Microarquitecturas y Softcores                \r\n");
	xil_printf("  AUTOR   : Ing. Espínola Maximiliano A.                   \r\n");
	xil_printf("  SIU     : e2603                   \r\n");
	xil_printf("============================================================\r\n");
	xil_printf("\r\n");

	xil_printf("  [ SISTEMA INICIADO CORRECTAMENTE ]\r\n");
	xil_printf("\r\n");

	xil_printf("  INTERFAZ DE CONTROL UART\r\n");
	xil_printf("  --------------------------------------------------------\r\n");
	xil_printf("  COMANDOS DISPONIBLES:\r\n");
	xil_printf("\r\n");
	xil_printf("    F1  -> Configurar frecuencia:  1 kHz\r\n");
	xil_printf("    F2  -> Configurar frecuencia: 10 kHz\r\n");
	xil_printf("    F3  -> Configurar frecuencia: 100 kHz\r\n");
	xil_printf("    D<N> -> Configurar Duty Cycle (0 a 100 %)\r\n");
	xil_printf("    ?   -> Consultar estado actual del PWM\r\n");
	xil_printf("\r\n");
	xil_printf("  ESTADO INICIAL DEL SISTEMA\r\n");
	xil_printf("  --------------------------------------------------------\r\n");
	xil_printf("    Frecuencia : %d kHz\r\n",
	           (int)pwm_read(PWM_REG_FREQ) == 1 ? 1 :
	           (int)pwm_read(PWM_REG_FREQ) == 2 ? 10 : 100);
	xil_printf("    Duty Cycle : %d %%\r\n",
	           (int)pwm_read(PWM_REG_DUTY));
	xil_printf("\r\n");
	xil_printf("============================================================\r\n");
	xil_printf("  Ingrese un comando y presione ENTER...\r\n");
	xil_printf("============================================================\r\n");
	xil_printf("\r\n");

    /* Descartar basura previa en el FIFO de recepcion */
    while (XUartPs_IsReceiveData(UART_BASEADDR)) {
        (void)XUartPs_RecvByte(UART_BASEADDR);
    }

    for (;;) {
        if (XUartPs_IsReceiveData(UART_BASEADDR)) {
            on_char(XUartPs_RecvByte(UART_BASEADDR));
        }
    }

    return 0;
}
