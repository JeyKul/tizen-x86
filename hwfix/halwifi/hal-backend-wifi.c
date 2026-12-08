/*
 * Minimal Wi-Fi HAL backend for PCs: the driver (iwlwifi) and its firmware
 * are built into the kernel, so there is nothing to load or download.
 * net-config then starts wpa_supplicant and connman takes over.
 */
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <hal/hal-common-interface.h>
#include <hal/hal-wifi-interface-1.h>

static int pc_wifi_start(const char *ifname)
{
	(void)ifname;
	return 0;
}

static int pc_wifi_stop(const char *ifname)
{
	(void)ifname;
	return 0;
}

static int pc_wifi_get_mac(const char *ifname, char **mac)
{
	char path[128], buf[32] = { 0 };
	FILE *f;

	if (!ifname || !mac)
		return -EINVAL;
	snprintf(path, sizeof(path), "/sys/class/net/%s/address", ifname);
	f = fopen(path, "r");
	if (!f)
		return -errno;
	if (!fgets(buf, sizeof(buf), f)) {
		fclose(f);
		return -EIO;
	}
	fclose(f);
	buf[strcspn(buf, "\n")] = '\0';
	*mac = strdup(buf);
	return *mac ? 0 : -ENOMEM;
}

static int pc_wifi_device_control(const char *command, int argc, char *argv[])
{
	(void)command; (void)argc; (void)argv;
	return -ENOTSUP;
}

static int pc_wifi_init(void **data)
{
	hal_backend_wifi_funcs *funcs;

	if (!data || !*data)
		return -EINVAL;
	funcs = *data;
	funcs->sta_start = pc_wifi_start;
	funcs->p2p_start = pc_wifi_start;
	funcs->softap_start = pc_wifi_start;
	funcs->stop = pc_wifi_stop;
	funcs->get_mac = pc_wifi_get_mac;
	funcs->device_control = pc_wifi_device_control;
	return 0;
}

static int pc_wifi_exit(void *data)
{
	(void)data;
	return 0;
}

__attribute__((visibility("default")))
hal_backend hal_backend_wifi_data = {
	.name = "wifi-pc",
	.vendor = "generic",
	.init = pc_wifi_init,
	.exit = pc_wifi_exit,
	.major_version = 1,
	.minor_version = 0,
};
