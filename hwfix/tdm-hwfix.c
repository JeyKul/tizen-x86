/*
 * LD_PRELOAD shim for enlightenment on real hardware.
 *
 * hal-backend-tdm-drm 2.2.5 assumes every connector gets its own CRTC and
 * never resets crtc_id between connectors. On i915 (5 connectors, 3 CRTCs)
 * the extra connectors end up on a nonexistent pipe without a primary
 * plane, init fails, and the error path double-frees mode_res/plane_res.
 * Report only connected connectors (at most one per CRTC) to the caller.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdio.h>
#include <xf86drmMode.h>

drmModeResPtr drmModeGetResources(int fd)
{
	static drmModeResPtr (*real)(int);
	static drmModeConnectorPtr (*get_conn)(int, uint32_t);
	static void (*free_conn)(drmModeConnectorPtr);
	drmModeResPtr res;
	int i, n = 0;

	if (!real) {
		real = (drmModeResPtr (*)(int))dlsym(RTLD_NEXT, "drmModeGetResources");
		get_conn = (drmModeConnectorPtr (*)(int, uint32_t))dlsym(RTLD_NEXT, "drmModeGetConnector");
		free_conn = (void (*)(drmModeConnectorPtr))dlsym(RTLD_NEXT, "drmModeFreeConnector");
	}
	if (!real)
		return NULL;
	res = real(fd);
	if (!res || res->count_connectors <= 1 || !get_conn || !free_conn)
		return res;

	for (i = 0; i < res->count_connectors; i++) {
		drmModeConnectorPtr c = get_conn(fd, res->connectors[i]);
		int ok = c && c->connection == DRM_MODE_CONNECTED && c->count_encoders > 0;

		if (c)
			free_conn(c);
		if (ok && n < res->count_crtcs)
			res->connectors[n++] = res->connectors[i];
	}
	if (n == 0)
		n = 1;

	fprintf(stderr, "tdm-hwfix: %d of %d connectors kept\n", n, res->count_connectors);
	res->count_connectors = n;
	return res;
}
