#include "DTIconSVGBridge.h"

#include <cairo/cairo.h>
#include <librsvg/rsvg.h>
#include <glib-object.h>
#include <string.h>

int dticon_svg_render(const char *path, int width, int height,
                      uint32_t *argb_pixels, size_t pixel_count) {
    if (!path || !argb_pixels || width <= 0 || height <= 0 ||
        pixel_count < (size_t)width * (size_t)height) return 0;

    GError *error = NULL;
    RsvgHandle *handle = rsvg_handle_new_from_file(path, &error);
    if (!handle) {
        if (error) g_error_free(error);
        return 0;
    }

    cairo_surface_t *surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, width, height);
    cairo_t *context = cairo_create(surface);
    cairo_set_operator(context, CAIRO_OPERATOR_SOURCE);
    cairo_set_source_rgba(context, 0, 0, 0, 0);
    cairo_paint(context);
    cairo_set_operator(context, CAIRO_OPERATOR_OVER);

    RsvgRectangle viewport = {0, 0, (double)width, (double)height};
    const gboolean rendered = rsvg_handle_render_document(handle, context, &viewport, &error);
    cairo_surface_flush(surface);

    if (rendered && cairo_status(context) == CAIRO_STATUS_SUCCESS &&
        cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS) {
        const unsigned char *data = cairo_image_surface_get_data(surface);
        const int stride = cairo_image_surface_get_stride(surface);
        for (int y = 0; y < height; ++y)
            memcpy(argb_pixels + (size_t)y * width, data + (size_t)y * stride,
                   (size_t)width * sizeof(uint32_t));
    }

    if (error) g_error_free(error);
    cairo_destroy(context);
    cairo_surface_destroy(surface);
    g_object_unref(handle);
    return rendered ? 1 : 0;
}
