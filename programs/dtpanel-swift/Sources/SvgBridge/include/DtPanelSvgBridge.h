#ifndef DT_PANEL_SVG_BRIDGE_H
#define DT_PANEL_SVG_BRIDGE_H
#include <stddef.h>
#include <stdint.h>
int dtpanel_svg_render(const char *path, int width, int height, uint32_t *pixels, size_t count);
#endif
