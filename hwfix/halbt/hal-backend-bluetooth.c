/*
 * Minimal Bluetooth HAL backend for PCs: the controller is a USB device handled
 * by btusb (firmware loaded by the kernel), so there is nothing to power up or
 * attach. bt-core starts/stops bluetoothd (bluez-start.service) itself after
 * calling start(); it runs unprivileged, so the backend must not try to.
 */
#include <errno.h>
#include <hal/hal-common-interface.h>
#include <hal/hal-bluetooth-interface-1.h>

static int pc_bt_start(void)
{
	return 0;
}

static int pc_bt_stop(void)
{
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
