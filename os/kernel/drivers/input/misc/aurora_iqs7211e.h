/* SPDX-License-Identifier: GPL-2.0 */
/*
 * Azoteq IQS7211E trackpad controller: register map and the sensor layout of
 * the Aurora right-temple touchpad (hardware/temple-touchpad).
 *
 * Register addresses and bits are from the IQS7211E datasheet v1.5 (memory
 * map, section 12) and the mainline Linux driver
 * drivers/input/touchscreen/iqs7211.c. Every register is a 16-bit little-
 * endian word; byte arrays (Rx/Tx map, cycle allocation) are written as a
 * burst starting at the given word address.
 *
 * Pure C with no kernel dependencies, so iqs7211e_build_cycles() is shared
 * by the driver, the host unit test (os/kernel/test) and, as a port, the
 * Pico USB-mouse bridge (hardware/temple-touchpad/pico/code.py).
 */
#ifndef AURORA_IQS7211E_H
#define AURORA_IQS7211E_H

#ifdef __KERNEL__
#include <linux/types.h>
#else
#include <stdint.h>
typedef uint8_t u8;
typedef uint16_t u16;
#endif

#define IQS7211E_I2C_ADDR		0x56	/* datasheet 11.2; check with i2cdetect */
#define IQS7211E_PROD_NUM		1112

/* Read-only report block, read in one burst from REL_X to F2_AREA */
#define IQS7211E_REG_PROD_NUM		0x00
#define IQS7211E_REG_REL_X		0x0A	/* s16, movement since the last report */
#define IQS7211E_REG_REL_Y		0x0B
#define IQS7211E_REG_GESTURES		0x0E
#define IQS7211E_REG_INFO		0x0F
#define IQS7211E_REG_F1_X		0x10	/* finger 1: X, Y, strength, area */
#define IQS7211E_REG_F2_X		0x14	/* finger 2: X, Y, strength, area */
#define IQS7211E_REPORT_FIRST		IQS7211E_REG_REL_X
#define IQS7211E_REPORT_WORDS		14	/* 0x0A .. 0x17 */
#define IQS7211E_NO_TOUCH		0xFFFF	/* X/Y of a finger that is not down */
#define IQS7211E_COMMS_ERROR		0xEEEE	/* read outside a communication window */

/* Settings */
#define IQS7211E_REG_SYS_CTRL		0x33
#define IQS7211E_REG_CONFIG		0x34
#define IQS7211E_REG_TP_RX		0x41	/* hi: total Rx, lo: trackpad settings */
#define IQS7211E_REG_TP_TX		0x42	/* hi: max touches, lo: total Tx */
#define IQS7211E_REG_X_RES		0x43
#define IQS7211E_REG_Y_RES		0x44
#define IQS7211E_REG_GESTURE_EN		0x4B
#define IQS7211E_REG_RXTX_MAP		0x56	/* 13 bytes */
#define IQS7211E_REG_CYCLES_A		0x5D	/* cycles 0-9, 3 bytes each */
#define IQS7211E_REG_CYCLES_B		0x6C	/* cycles 10-20, 3 bytes each */

#define IQS7211E_SYS_CTRL_ACK_RESET	(1u << 7)
#define IQS7211E_SYS_CTRL_TP_ATI	(1u << 5)	/* re-calibrate the trackpad */

#define IQS7211E_CONFIG_COMMS_REQ	(1u << 4)
#define IQS7211E_CONFIG_COMMS_END	(1u << 6)
#define IQS7211E_CONFIG_EVENT_MODE	(1u << 8)	/* RDY only on events */
#define IQS7211E_CONFIG_GESTURE_EVENT	(1u << 9)
#define IQS7211E_CONFIG_TP_EVENT	(1u << 10)	/* finger moved / touched / lifted */
#define IQS7211E_CONFIG_ATI_EVENT	(1u << 11)
#define IQS7211E_CONFIG_EVENT_MASK	0x7F00u

#define IQS7211E_INFO_SHOW_RESET	(1u << 7)
#define IQS7211E_INFO_TP_ATI_ERROR	(1u << 3)

#define IQS7211E_NUM_PINS		13	/* RX0-7/TX0-7, TX8-12 */
#define IQS7211E_NUM_RX_PINS		8
#define IQS7211E_CYCLES_A		10
#define IQS7211E_CYCLES_B		11
#define IQS7211E_NUM_CYCLES		(IQS7211E_CYCLES_A + IQS7211E_CYCLES_B)
#define IQS7211E_CYCLE_UNUSED		0xFF

/*
 * Aurora temple touchpad: 3 Rx rows (top copper) x 9 Tx columns (bottom
 * copper), 55 x 9 mm. Keep in step with hardware/temple-touchpad/design.py
 * (ROW_PINS, COL_PINS). Column 1 is at the hinge end.
 */
#define AURORA_TP_NUM_RX	3
#define AURORA_TP_NUM_TX	9
#define AURORA_TP_RX_MAP	{ 2, 3, 4 }
#define AURORA_TP_TX_MAP	{ 5, 6, 7, 8, 9, 10, 11, 12, 1 }
#define AURORA_TP_X_RES		2200	/* 40 counts per mm along the temple */
#define AURORA_TP_Y_RES		360	/* 40 counts per mm across it */
#define AURORA_TP_LENGTH_UM	55000

/*
 * Fill the 13-byte Rx/Tx map and the 21 x 3-byte cycle allocation for a grid
 * of n_rx rows on rx[] and n_tx columns on tx[]. Channel numbers are
 * tx_index * n_rx + rx_index. Each cycle measures up to two channels at once:
 * slot 0 takes channels on RX0-3, slot 1 channels on RX4-7, and a cycle may
 * not span two Tx pins (same rule as the mainline driver).
 *
 * Returns the number of cycles used, or -1 if the grid does not fit.
 */
static inline int iqs7211e_build_cycles(const u8 *rx, int n_rx, const u8 *tx, int n_tx,
					u8 map[IQS7211E_NUM_PINS],
					u8 cycles[IQS7211E_NUM_CYCLES][3])
{
	int i, j, k, start = 0, used = 0;

	if (n_rx < 1 || n_tx < 1 || n_rx > IQS7211E_NUM_RX_PINS || n_rx + n_tx > IQS7211E_NUM_PINS)
		return -1;
	for (i = 0; i < IQS7211E_NUM_PINS; i++)
		map[i] = 0;
	for (i = 0; i < n_rx; i++) {
		if (rx[i] >= IQS7211E_NUM_RX_PINS)
			return -1;
		map[i] = rx[i];
	}
	for (i = 0; i < n_tx; i++) {
		if (tx[i] >= IQS7211E_NUM_PINS)
			return -1;
		for (j = 0; j < n_rx; j++)
			if (rx[j] == tx[i])
				return -1;
		map[n_rx + i] = tx[i];
	}
	for (k = 0; k < IQS7211E_NUM_CYCLES; k++) {
		cycles[k][0] = 0x05;
		cycles[k][1] = IQS7211E_CYCLE_UNUSED;
		cycles[k][2] = IQS7211E_CYCLE_UNUSED;
	}
	for (i = 0; i < n_tx; i++) {
		int stop = start;

		for (j = 0; j < n_rx; j++) {
			int slot = rx[j] < 4 ? 1 : 2;

			for (k = start; k < IQS7211E_NUM_CYCLES; k++)
				if (cycles[k][slot] == IQS7211E_CYCLE_UNUSED)
					break;
			if (k == IQS7211E_NUM_CYCLES)
				return -1;
			cycles[k][slot] = (u8)(i * n_rx + j);
			if (k > stop)
				stop = k;
		}
		start = stop + 1;
		used = start;
	}
	return used;
}

#endif
