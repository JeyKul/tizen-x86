/*
 * Battery HAL backend for PCs/laptops: reports the first power_supply of type
 * "Battery" (e.g. BAT0) and whether a "Mains" supply (AC) is online. The
 * emulator backend it replaces reads the emulator's virtual battery, which
 * does not exist on real hardware, so deviced saw no battery and warned
 * "battery low" on every boot.
 *
 * Updates: udev power_supply events (plug/unplug, most state changes) plus a
 * 30 s poll, since ACPI batteries don't send an event for every percent.
 */
#include <dirent.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <glib.h>
#include <glib-unix.h>
#include <libudev.h>
#include <hal/hal-common-interface.h>
#include <hal/hal-device-battery-interface.h>

#define PS_DIR "/sys/class/power_supply"
#define POLL_SECONDS 30

static struct {
	hal_device_battery_updated_cb cb;
	void *data;
	struct udev *udev;
	struct udev_monitor *mon;
	guint watch, poll;
} st;

static int read_str(const char *dir, const char *name, char *buf, size_t len)
{
	char path[256];
	FILE *f;

	snprintf(path, sizeof(path), PS_DIR "/%s/%s", dir, name);
	f = fopen(path, "r");
	if (!f)
		return -errno;
	if (!fgets(buf, len, f)) {
		fclose(f);
		return -EIO;
	}
	fclose(f);
	buf[strcspn(buf, "\n")] = 0;
	return 0;
}

static int read_int(const char *dir, const char *name, int def)
{
	char buf[32];

	if (read_str(dir, name, buf, sizeof(buf)) < 0)
		return def;
	return atoi(buf);
}

/* first supply of the given type ("Battery", "Mains") */
static int find_supply(const char *type, char *name, size_t len)
{
	struct dirent *e;
	char buf[32];
	DIR *d = opendir(PS_DIR);
	int found = 0;

	if (!d)
		return 0;
	while (!found && (e = readdir(d))) {
		if (e->d_name[0] == '.')
			continue;
		if (read_str(e->d_name, "type", buf, sizeof(buf)) == 0 && !strcmp(buf, type)) {
			snprintf(name, len, "%s", e->d_name);
			found = 1;
		}
	}
	closedir(d);
	return found;
}

static int report(hal_device_battery_updated_cb cb, void *data)
{
	static char status[32], health[32];
	hal_device_battery_info_s info = { 0 };
	char bat[64], ac[64];
	int cur;

	if (!cb)
		return -EINVAL;
	if (!find_supply("Battery", bat, sizeof(bat)))
		return -ENODEV;

	if (read_str(bat, "status", status, sizeof(status)) < 0)
		snprintf(status, sizeof(status), "Unknown");
	/* deviced knows Charging/Discharging/Full/Not charging */
	if (!strcmp(status, "Unknown"))
		snprintf(status, sizeof(status), "Not charging");
	if (read_str(bat, "health", health, sizeof(health)) < 0)
		snprintf(health, sizeof(health), "Good");

	info.name = "battery";
	info.status = status;
	info.health = health;
	info.present = read_int(bat, "present", 1);
	info.capacity = read_int(bat, "capacity", 100);
	info.online = find_supply("Mains", ac, sizeof(ac)) ? read_int(ac, "online", 0) : 0;
	info.power_source = info.online ? HAL_DEVICE_BATTERY_POWER_SOURCE_AC :
		HAL_DEVICE_BATTERY_POWER_SOURCE_NONE;

	/* sysfs reports the magnitude; Tizen: positive charging, negative discharging */
	cur = read_int(bat, "current_now", 0);
	if (cur > 0 && !strcmp(status, "Discharging"))
		cur = -cur;
	info.current_now = info.current_average = cur;
	info.voltage_now = info.voltage_average = read_int(bat, "voltage_now", 4000000);
	/* ACPI laptop batteries have no temperature: a normal value like the
	 * emulator's, so deviced never sees overheat */
	info.temperature = read_int(bat, "temp", 300) / 10;

	cb(&info, data);
	return 0;
}

static gboolean on_udev(gint fd, GIOCondition cond, gpointer user)
{
	struct udev_device *dev = udev_monitor_receive_device(st.mon);

	if (dev)
		udev_device_unref(dev);
	report(st.cb, st.data);
	return G_SOURCE_CONTINUE;
}

static gboolean on_poll(gpointer user)
{
	report(st.cb, st.data);
	return G_SOURCE_CONTINUE;
}

static int battery_register_changed_event(hal_device_battery_updated_cb cb, void *data)
{
	if (st.cb)
		return -EEXIST;
	st.cb = cb;
	st.data = data;

	st.udev = udev_new();
	if (st.udev) {
		st.mon = udev_monitor_new_from_netlink(st.udev, "udev");
		if (st.mon && udev_monitor_filter_add_match_subsystem_devtype(st.mon, "power_supply", NULL) >= 0 &&
		    udev_monitor_enable_receiving(st.mon) >= 0)
			st.watch = g_unix_fd_add(udev_monitor_get_fd(st.mon), G_IO_IN, on_udev, NULL);
	}
	st.poll = g_timeout_add_seconds(POLL_SECONDS, on_poll, NULL);
	return 0;
}

static void battery_unregister_changed_event(hal_device_battery_updated_cb cb)
{
	if (st.watch)
		g_source_remove(st.watch);
	if (st.poll)
		g_source_remove(st.poll);
	if (st.mon)
		udev_monitor_unref(st.mon);
	if (st.udev)
		udev_unref(st.udev);
	memset(&st, 0, sizeof(st));
}

static int battery_get_current_state(hal_device_battery_updated_cb cb, void *data)
{
	return report(cb, data);
}

static int battery_init(void **data)
{
	hal_backend_device_battery_funcs *funcs;

	if (!data)
		return -EINVAL;
	funcs = *(hal_backend_device_battery_funcs **)data;
	if (!funcs)
		return -EINVAL;

	funcs->register_changed_event = battery_register_changed_event;
	funcs->unregister_changed_event = battery_unregister_changed_event;
	funcs->get_current_state = battery_get_current_state;
	return 0;
}

static int battery_exit(void *data)
{
	return 0;
}

hal_backend __attribute__((visibility("default"))) hal_backend_device_battery_data = {
	.name = "battery",
	.vendor = "PC",
	.init = battery_init,
	.exit = battery_exit,
	.major_version = 1,
	.minor_version = 0,
};
