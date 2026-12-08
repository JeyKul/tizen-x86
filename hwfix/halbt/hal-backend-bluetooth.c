/*
 * Minimal Bluetooth HAL backend for PCs: the controller is a USB device handled
 * by btusb (firmware loaded by the kernel), so "start" only has to make sure
 * bluetoothd is running; bluetooth-frwk talks to it over D-Bus.
 */
#include <errno.h>
#include <stdlib.h>
#include <hal/hal-common-interface.h>
#include <hal/hal-bluetooth-interface-1.h>

static int pc_bt_start(void)
{
	int rc = system("/usr/bin/systemctl start bluez-start.service");

	return rc == 0 ? 0 : -EIO;
}

static int pc_bt_stop(void)
{
	/* keep bluetoothd running; adapter power is managed through BlueZ */
	return 0;
}

static int pc_bt_init(void **data)
{
	hal_backend_bluetooth_funcs *funcs;

	if (!data || !*data)
		return -EINVAL;
	funcs = *data;
	funcs->start = pc_bt_start;
	funcs->stop = pc_bt_stop;
	return 0;
}

static int pc_bt_exit(void *data)
{
	(void)data;
	return 0;
}

__attribute__((visibility("default")))
hal_backend hal_backend_bluetooth_data = {
	.name = "bluetooth-pc",
	.vendor = "generic",
	.init = pc_bt_init,
	.exit = pc_bt_exit,
	.major_version = 1,
	.minor_version = 0,
};
