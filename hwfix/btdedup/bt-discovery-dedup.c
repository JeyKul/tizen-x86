/*
 * LD_PRELOAD shim: report each Bluetooth device once per discovery.
 *
 * bt-service sends DeviceFound for every BlueZ property change (RSSI updates
 * included), and the Flutter homescreen/settings appends every event to its
 * list, so one phone shows up hundreds of times. Wrap the C API discovery
 * callback and drop repeats for an address already reported in this scan,
 * unless the device's name only now became known.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <pthread.h>
#include <stdbool.h>
#include <string.h>
#include <bluetooth.h>

#define MAX_SEEN 256

static bt_adapter_device_discovery_state_changed_cb app_cb;
static void *app_data;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static struct { char addr[18]; bool named; } seen[MAX_SEEN];
static int n_seen;

static bool should_forward(const bt_adapter_device_discovery_info_s *info)
{
	bool named = info->remote_name && info->remote_name[0];
	bool fwd = true;
	int i;

	if (!info->remote_address)
		return true;
	pthread_mutex_lock(&lock);
	for (i = 0; i < n_seen; i++) {
		if (strcmp(seen[i].addr, info->remote_address))
			continue;
		fwd = named && !seen[i].named;
		seen[i].named |= named;
		break;
	}
	if (i == n_seen && n_seen < MAX_SEEN) {
		strncpy(seen[n_seen].addr, info->remote_address, sizeof(seen[0].addr) - 1);
		seen[n_seen++].named = named;
	}
	pthread_mutex_unlock(&lock);
	return fwd;
}

static void wrapper(int result, bt_adapter_device_discovery_state_e state,
		    bt_adapter_device_discovery_info_s *info, void *user_data)
{
	(void)user_data;
	if (state == BT_ADAPTER_DEVICE_DISCOVERY_STARTED) {
		pthread_mutex_lock(&lock);
		n_seen = 0;
		pthread_mutex_unlock(&lock);
	} else if (state == BT_ADAPTER_DEVICE_DISCOVERY_FOUND && info && !should_forward(info)) {
		return;
	}
	if (app_cb)
		app_cb(result, state, info, app_data);
}

int bt_adapter_set_device_discovery_state_changed_cb(bt_adapter_device_discovery_state_changed_cb cb,
						     void *user_data)
{
	static int (*real)(bt_adapter_device_discovery_state_changed_cb, void *);

	if (!real)
		real = (int (*)(bt_adapter_device_discovery_state_changed_cb, void *))
			dlsym(RTLD_NEXT, "bt_adapter_set_device_discovery_state_changed_cb");
	if (!real)
		return -1;
	app_cb = cb;
	app_data = user_data;
	return real(cb ? wrapper : NULL, NULL);
}
