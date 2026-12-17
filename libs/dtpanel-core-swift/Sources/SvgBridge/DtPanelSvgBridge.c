#include "DtPanelSvgBridge.h"
#include <cairo/cairo.h>
#include <dlfcn.h>
#include <string.h>

typedef struct RsvgHandle RsvgHandle;
typedef struct { double x, y, width, height; } RsvgRectangleCompat;
typedef struct { unsigned int domain; int code; char *message; } GErrorCompat;
typedef RsvgHandle *(*RsvgNewFromFile)(const char *, GErrorCompat **);
typedef int (*RsvgRenderDocument)(RsvgHandle *, cairo_t *, const RsvgRectangleCompat *, GErrorCompat **);
typedef void (*GObjectUnref)(void *);
typedef void (*GErrorFree)(GErrorCompat *);

static void *rsvg_handle;
static void *gobject_handle;
static void *glib_handle;
static RsvgNewFromFile rsvg_new_from_file;
static RsvgRenderDocument rsvg_render_document;
static GObjectUnref g_object_unref_fn;
static GErrorFree g_error_free_fn;
static int tried_load;

static void load_rsvg_runtime(void) {
    if (tried_load) return;
    tried_load = 1;
#if defined(__APPLE__)
    const char *rsvg_names[] = {"librsvg-2.dylib", "/opt/homebrew/lib/librsvg-2.dylib", NULL};
    const char *gobject_names[] = {"libgobject-2.0.dylib", "/opt/homebrew/lib/libgobject-2.0.dylib", NULL};
    const char *glib_names[] = {"libglib-2.0.dylib", "/opt/homebrew/lib/libglib-2.0.dylib", NULL};
#else
    const char *rsvg_names[] = {"librsvg-2.so.2", "librsvg-2.so", NULL};
    const char *gobject_names[] = {"libgobject-2.0.so.0", "libgobject-2.0.so", NULL};
    const char *glib_names[] = {"libglib-2.0.so.0", "libglib-2.0.so", NULL};
#endif
    for (int i = 0; rsvg_names[i] && !rsvg_handle; ++i)
        rsvg_handle = dlopen(rsvg_names[i], RTLD_NOW | RTLD_LOCAL);
    for (int i = 0; gobject_names[i] && !gobject_handle; ++i)
        gobject_handle = dlopen(gobject_names[i], RTLD_NOW | RTLD_LOCAL);
    for (int i = 0; glib_names[i] && !glib_handle; ++i)
        glib_handle = dlopen(glib_names[i], RTLD_NOW | RTLD_LOCAL);
    if (!rsvg_handle || !gobject_handle || !glib_handle) return;
    rsvg_new_from_file = (RsvgNewFromFile)dlsym(rsvg_handle, "rsvg_handle_new_from_file");
    rsvg_render_document = (RsvgRenderDocument)dlsym(rsvg_handle, "rsvg_handle_render_document");
    g_object_unref_fn = (GObjectUnref)dlsym(gobject_handle, "g_object_unref");
    g_error_free_fn = (GErrorFree)dlsym(glib_handle, "g_error_free");
}

int dtpanel_svg_render(const char *path, int width, int height, uint32_t *pixels, size_t count) {
    if (!path || !pixels || width < 1 || height < 1 || count < (size_t)width * height) return 0;
    load_rsvg_runtime();
    if (!rsvg_new_from_file || !rsvg_render_document || !g_object_unref_fn) return 0;

    GErrorCompat *error = NULL;
    RsvgHandle *handle = rsvg_new_from_file(path, &error);
    if (!handle) { if (error && g_error_free_fn) g_error_free_fn(error); return 0; }
    cairo_surface_t *surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, width, height);
    cairo_t *cr = cairo_create(surface);
    cairo_set_operator(cr, CAIRO_OPERATOR_CLEAR); cairo_paint(cr); cairo_set_operator(cr, CAIRO_OPERATOR_OVER);
    RsvgRectangleCompat viewport = {0, 0, width, height};
    int ok = rsvg_render_document(handle, cr, &viewport, &error);
    cairo_surface_flush(surface);
    if (ok && cairo_status(cr) == CAIRO_STATUS_SUCCESS && cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS) {
        const unsigned char *data = cairo_image_surface_get_data(surface);
        int stride = cairo_image_surface_get_stride(surface);
        for (int y = 0; y < height; ++y)
            memcpy(pixels + (size_t)y * width, data + (size_t)y * stride, (size_t)width * sizeof(uint32_t));
    }
    if (error && g_error_free_fn) g_error_free_fn(error);
    cairo_destroy(cr); cairo_surface_destroy(surface); g_object_unref_fn(handle);
    return ok ? 1 : 0;
}
