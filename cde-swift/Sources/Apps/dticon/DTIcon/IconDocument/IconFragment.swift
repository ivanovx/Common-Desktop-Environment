import CDEImages
import Foundation

struct IconFragment {
    var width: Int
    var height: Int
    var pixels: [RGBA]
    subscript(_ x: Int, _ y: Int) -> RGBA {
        get { x >= 0 && y >= 0 && x < width && y < height ? pixels[y * width + x] : .transparent }
        set { if x >= 0 && y >= 0 && x < width && y < height { pixels[y * width + x] = newValue } }
    }
}
