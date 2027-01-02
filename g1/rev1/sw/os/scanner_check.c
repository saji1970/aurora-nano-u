/* Is there something on the scanner's SPI port, and does it answer? Run from the shell:
 * scanner-check. It speaks to the stand-in of the simulation (sim/g1r1_tb.cpp): identity,
 * then a 64 x 64 picture. A real reader needs its own commands here. */
#include <fcntl.h>
#include <linux/spi/spidev.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>
#define DEV "/dev/spidev1.0"

static int fd;
static int xfer(const uint8_t *tx, uint8_t *rx, unsigned n)
{
	struct spi_ioc_transfer t = { .tx_buf = (uintptr_t)tx, .rx_buf = (uintptr_t)rx, .len = n };

	return ioctl(fd, SPI_IOC_MESSAGE(1), &t) == (int)n ? 0 : -1;
}

int main(void)
{
	static uint8_t tx[4097], rx[4097];
	const uint8_t take[2] = { 0x81, 1 };
	int bad = 0;

	fd = open(DEV, O_RDWR);
	if (fd < 0) { perror(DEV); return 1; }
	if (xfer(tx, rx, 2)) { perror("transfer"); return 1; }
	printf("scanner identity %02x\n", rx[1]);
	if (rx[1] != 0xA5) return 1;
	if (xfer(take, rx, 2)) { perror("transfer"); return 1; }
	usleep(20000);
	tx[0] = 2;
	if (xfer(tx, rx, sizeof tx)) { perror("transfer"); return 1; }
	for (int i = 0; i < 4096; i++) bad += rx[i + 1] != (uint8_t)(((i % 64) * (i % 64) + (i / 64) * (i / 64)) / 8);
	printf("scanner picture: %d of 4096 bytes wrong\n", bad);
	return bad != 0;
}
