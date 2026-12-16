#include "DtPanelSvgBridge.h"
#include <cairo/cairo.h>
#include <librsvg/rsvg.h>
#include <glib-object.h>
#include <string.h>

int dtpanel_svg_render(const char *path, int width, int height, uint32_t *pixels, size_t count) {
    if (!path || !pixels || width < 1 || height < 1 || count < (size_t)width * height) return 0;
    GError *error = NULL;
    RsvgHandle *handle = rsvg_handle_new_from_file(path, &error);
    if (!handle) { if (error) g_error_free(error); return 0; }
    cairo_surface_t *surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, width, height);
    cairo_t *cr = cairo_create(surface);
    cairo_set_operator(cr, CAIRO_OPERATOR_CLEAR); cairo_paint(cr); cairo_set_operator(cr, CAIRO_OPERATOR_OVER);
    RsvgRectangle viewport = {0, 0, width, height};
    gboolean ok = rsvg_handle_render_document(handle, cr, &viewport, &error);
    cairo_surface_flush(surface);
    if (ok && cairo_status(cr) == CAIRO_STATUS_SUCCESS && cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS) {
        const unsigned char *data = cairo_image_surface_get_data(surface);
        int stride = cairo_image_surface_get_stride(surface);
        for (int y = 0; y < height; ++y) memcpy(pixels + (size_t)y * width, data + (size_t)y * stride, (size_t)width * 4);
    }
    if (error) g_error_free(error); cairo_destroy(cr); cairo_surface_destroy(surface); g_object_unref(handle);
    return ok ? 1 : 0;
}
