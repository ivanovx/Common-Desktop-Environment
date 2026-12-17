/*
 * xshot - save the root window of $DISPLAY as a PNG (no external tools).
 *
 * Build:  cc -O2 -o xshot xshot.c -lX11 -lz
 * Run:    DISPLAY=:5 ./xshot out.png
 */
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <zlib.h>

static void put32(unsigned char *p, uint32_t v)
{
    p[0] = v >> 24; p[1] = v >> 16; p[2] = v >> 8; p[3] = v;
}

static void chunk(FILE *f, const char *type, const unsigned char *data, uint32_t length)
{
    unsigned char header[8];
    put32(header, length);
    memcpy(header + 4, type, 4);
    fwrite(header, 1, 8, f);
    if (length) fwrite(data, 1, length, f);
    uint32_t crc = crc32(0, (const unsigned char *)type, 4);
    if (length) crc = crc32(crc, data, length);
    unsigned char tail[4];
    put32(tail, crc);
    fwrite(tail, 1, 4, f);
}

int main(int argc, char **argv)
{
    if (argc < 2) { fprintf(stderr, "usage: xshot out.png\n"); return 2; }
    Display *display = XOpenDisplay(NULL);
    if (!display) return 1;
    Window root = DefaultRootWindow(display);
    XWindowAttributes attributes;
    XGetWindowAttributes(display, root, &attributes);
    XImage *image = XGetImage(display, root, 0, 0, attributes.width, attributes.height, AllPlanes, ZPixmap);
    if (!image) return 1;
    int w = image->width, h = image->height;
    size_t row = (size_t)w * 3 + 1;
    unsigned char *raw = malloc(row * h);
    for (int y = 0; y < h; y++) {
        raw[y * row] = 0;
        for (int x = 0; x < w; x++) {
            unsigned long pixel = XGetPixel(image, x, y);
            unsigned char *p = raw + y * row + 1 + x * 3;
            p[0] = (pixel & image->red_mask) >> 16;
            p[1] = (pixel & image->green_mask) >> 8;
            p[2] = pixel & image->blue_mask;
        }
    }
    uLongf packed_size = compressBound(row * h);
    unsigned char *packed = malloc(packed_size);
    compress2(packed, &packed_size, raw, row * h, 6);
    FILE *f = fopen(argv[1], "wb");
    if (!f) return 1;
    fwrite("\x89PNG\r\n\x1a\n", 1, 8, f);
    unsigned char ihdr[13];
    put32(ihdr, w); put32(ihdr + 4, h);
    ihdr[8] = 8; ihdr[9] = 2; ihdr[10] = 0; ihdr[11] = 0; ihdr[12] = 0;
    chunk(f, "IHDR", ihdr, 13);
    chunk(f, "IDAT", packed, packed_size);
    chunk(f, "IEND", NULL, 0);
    fclose(f);
    printf("%s: %dx%d\n", argv[1], w, h);
    return 0;
}
