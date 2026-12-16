#ifndef DT_ICON_SVG_BRIDGE_H
#define DT_ICON_SVG_BRIDGE_H

#include <stddef.h>
#include <stdint.h>

int dticon_svg_render(const char *path, int width, int height,
                      uint32_t *argb_pixels, size_t pixel_count);

#endif
