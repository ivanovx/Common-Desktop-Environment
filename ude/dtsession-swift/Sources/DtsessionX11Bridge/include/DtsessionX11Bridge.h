#ifndef DTSESSION_X11_BRIDGE_H
#define DTSESSION_X11_BRIDGE_H

typedef struct DtsessionWMBridge DtsessionWMBridge;

DtsessionWMBridge *dtsession_wm_bridge_open(const char *display_name);
int dtsession_wm_bridge_wait_ready(DtsessionWMBridge *bridge, int timeout_ms);
void dtsession_wm_bridge_close(DtsessionWMBridge *bridge);

#endif
