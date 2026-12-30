/* Demo pid_axi tren MicroBlaze: PID that (FPGA) dieu khien doi tuong mo phong (C) */
#include "xparameters.h"
#include "xil_io.h"
#include "xil_printf.h"

#define PID          XPAR_PID_AXI_0_BASEADDR
#define PID_CTRL     0x00
#define PID_SETPOINT 0x04
#define PID_FEEDBACK 0x08
#define PID_KP       0x0C
#define PID_KI       0x10
#define PID_KD       0x14
#define PID_I_LIM    0x18
#define PID_OUT_MIN  0x1C
#define PID_OUT_MAX  0x20
#define PID_U        0x24

#define CTRL_START   0x1
#define CTRL_CLEAR   0x2
#define STAT_DONE    0x1

#define wr(reg, val) Xil_Out32(PID + (reg), (u32)(val))
#define rd(reg)      Xil_In32(PID + (reg))

/* Dua vao gia tri do duoc, tra ve tin hieu dieu khien */
static int pid_step(int feedback)
{
    wr(PID_FEEDBACK, feedback);
    wr(PID_CTRL, CTRL_START);
    while (!(rd(PID_CTRL) & STAT_DONE));
    return (int)rd(PID_U);
}

static void closed_loop(int i_lim)
{
    int n, y, u, peak = 0;
    int y_q8 = 0;                              /* ngo ra doi tuong, 8 bit le */

    wr(PID_CTRL, CTRL_CLEAR);
    wr(PID_SETPOINT, 1000);
    wr(PID_KP, 512);                           /* 2.0  * 256 */
    wr(PID_KI, 13);                            /* 0.05 * 256 */
    wr(PID_KD, 128);                           /* 0.5  * 256 */
    wr(PID_I_LIM, i_lim);

    xil_printf("\r\ni_lim = %d\r\n", i_lim);
    for (n = 0; n <= 1500; n++) {
        y = y_q8 >> 8;
        if (y > peak) peak = y;
        u = pid_step(y);
        if (n % 50 == 0 && n <= 400)
            xil_printf("n=%d  y=%d  u=%d\r\n", n, y, u);
        y_q8 += (u * 256 - y_q8) >> 6;         /* doi tuong bac 1 */
    }
    xil_printf("dinh = %d, cuoi = %d\r\n", peak, y_q8 >> 8);
}

int main(void)
{
    int u;

    /* 1. Thu nhanh: chi co khau P, 1.5 * 100 = 150 */
    wr(PID_CTRL, CTRL_CLEAR);
    wr(PID_SETPOINT, 100);
    wr(PID_KP, 384);
    wr(PID_KI, 0);
    wr(PID_KD, 0);
    wr(PID_I_LIM, 1000);
    wr(PID_OUT_MIN, -1200);
    wr(PID_OUT_MAX, 1200);
    u = pid_step(0);
    xil_printf("\r\nTest P: u = %d -> %s\r\n", u, u == 150 ? "DUNG" : "SAI");

    /* 2. Vong kin: so sanh khong gioi han va co gioi han tich phan */
    closed_loop(32767);
    closed_loop(1050);

    while (1);
    return 0;
}
