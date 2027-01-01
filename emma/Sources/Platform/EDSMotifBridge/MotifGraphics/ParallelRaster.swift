import EDSWork
import Foundation

/// Runs independent rasterization jobs, in parallel when that pays off.
///
/// Parallel work has a fixed cost (waking worker threads, joining them). For a single small job, e.g. one title bar after a focus
/// change, running inline is faster; for many frames, or large ones, the
/// work is spread over some cores.
public enum ParallelRaster {
    /// Below this many pixels in total the batch runs on the calling thread.
    public static let parallelThreshold = 96 * 1024

    public static func perform(_ count: Int, pixels: Int, _ work: (Int) -> Void) {
        guard count > 0 else { return }
        if count == 1 || pixels < parallelThreshold {
            for index in 0..<count { work(index) }
        } else {
            // Each job touches only its own raster; the caller guarantees that.
            BackgroundWork.parallel(count, work)
        }
    }
}
