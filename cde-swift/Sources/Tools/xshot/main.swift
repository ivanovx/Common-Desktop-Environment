import CCairo
import CX11
import Foundation
import WMToolSupport

// xshot: saves the root window of $DISPLAY as a PNG, with no other tools.
//   DISPLAY=:5 xshot out.png

let arguments = CommandLine.arguments
guard arguments.count >= 2 else {
    FileHandle.standardError.write(Data("usage: xshot out.png\n".utf8))
    exit(2)
}
let display = openDisplay("xshot")
var attributes = XWindowAttributes()
XGetWindowAttributes(display, display.root, &attributes)
guard let image = XGetImage(display, display.root, 0, 0, UInt32(attributes.width), UInt32(attributes.height),
                            UInt(bitPattern: -1), ZPixmap) else { exit(1) }
let w = image.pointee.width, h = image.pointee.height
let red = image.pointee.red_mask, green = image.pointee.green_mask, blue = image.pointee.blue_mask

// Cairo writes the PNG; its RGB24 pixels are 0x00RRGGBB words.
guard let surface = cairo_image_surface_create(CAIRO_FORMAT_RGB24, w, h) else { exit(1) }
cairo_surface_flush(surface)
let stride = Int(cairo_image_surface_get_stride(surface))
let pixels = cairo_image_surface_get_data(surface)!
for y in 0..<h {
    let row = (pixels + Int(y) * stride).withMemoryRebound(to: UInt32.self, capacity: Int(w)) { $0 }
    for x in 0..<w {
        let pixel = image.pointee.f.get_pixel(image, x, y)
        let r = (pixel & red) >> 16, g = (pixel & green) >> 8, b = pixel & blue
        row[Int(x)] = UInt32(truncatingIfNeeded: (r & 0xFF) << 16 | (g & 0xFF) << 8 | (b & 0xFF))
    }
}
cairo_surface_mark_dirty(surface)
let status = cairo_surface_write_to_png(surface, arguments[1])
cairo_surface_destroy(surface)
_ = image.pointee.f.destroy_image(image)
guard status == CAIRO_STATUS_SUCCESS else {
    FileHandle.standardError.write(Data("xshot: cannot write \(arguments[1])\n".utf8))
    exit(1)
}
print("\(arguments[1]): \(w)x\(h)")
