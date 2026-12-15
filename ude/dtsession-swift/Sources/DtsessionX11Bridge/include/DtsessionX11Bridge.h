#ifndef DTSESSION_X11_BRIDGE_H
#define DTSESSION_X11_BRIDGE_H

typedef struct DtsessionWMBridge DtsessionWMBridge;

DtsessionWMBridge *dtsession_wm_bridge_open(const char *display_name);
int dtsession_wm_bridge_fd(DtsessionWMBridge *bridge);
int dtsession_wm_bridge_wait_ready(DtsessionWMBridge *bridge, int timeout_ms);
/* 1: ready, 2: exit-session request, 3: lock-display request, 0: none */
int dtsession_wm_bridge_next_event(DtsessionWMBridge *bridge);
void dtsession_wm_bridge_close(DtsessionWMBridge *bridge);

#endif
