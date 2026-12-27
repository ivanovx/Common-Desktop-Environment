import DtPanelCore
import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// NVML, which comes with the driver of NVIDIA. Opened only when it is there.
final class NvidiaLibrary: @unchecked Sendable {
    static let shared = NvidiaLibrary()

    private struct Rates { var gpu: UInt32 = 0, memory: UInt32 = 0 }
    private struct Memory { var total: UInt64 = 0, free: UInt64 = 0, used: UInt64 = 0 }
    private typealias Initialize = @convention(c) () -> Int32
    private typealias Count = @convention(c) (UnsafeMutablePointer<UInt32>) -> Int32
    private typealias Handle = @convention(c) (UInt32, UnsafeMutablePointer<OpaquePointer?>) -> Int32
    private typealias Read = @convention(c) (OpaquePointer, UnsafeMutableRawPointer) -> Int32
    private typealias Name = @convention(c) (OpaquePointer, UnsafeMutablePointer<CChar>, UInt32) -> Int32

    private let rates: Read, memory: Read?
    private var devices: [(handle: OpaquePointer, name: String)] = []

    private init?() {
        let names = ["libnvidia-ml.so.1", "libnvidia-ml.so", "/usr/lib/wsl/lib/libnvidia-ml.so.1"]
        guard let library = names.lazy.compactMap({ dlopen($0, RTLD_NOW | RTLD_LOCAL) }).first else { return nil }
        func symbol<T>(_ name: String, _ type: T.Type) -> T? { dlsym(library, name).map { unsafeBitCast($0, to: type) } }
        guard let initialize = symbol("nvmlInit_v2", Initialize.self), let count = symbol("nvmlDeviceGetCount_v2", Count.self),
              let handle = symbol("nvmlDeviceGetHandleByIndex_v2", Handle.self),
              let rates = symbol("nvmlDeviceGetUtilizationRates", Read.self), initialize() == 0 else { return nil }
        self.rates = rates
        memory = symbol("nvmlDeviceGetMemoryInfo", Read.self)
        let title = symbol("nvmlDeviceGetName", Name.self)
        var number: UInt32 = 0
        guard count(&number) == 0 else { return nil }
        for index in 0..<number {
            var device: OpaquePointer?
            guard handle(index, &device) == 0, let device else { continue }
            var text = [CChar](repeating: 0, count: 96)
            let isNamed = title?(device, &text, UInt32(text.count)) == 0
            devices.append((device, isNamed ? String(cString: text) : "NVIDIA"))
        }
    }

    func read() -> [GraphicsUsage] {
        devices.compactMap { device in
            var rates = Rates(), memory = Memory()
            guard self.rates(device.handle, &rates) == 0 else { return nil }
            let hasMemory = self.memory?(device.handle, &memory) == 0 && memory.total > 0
            return GraphicsUsage(name: device.name, percent: Double(min(100, rates.gpu)),
                                 memory: hasMemory ? UsedAmount(used: Int(memory.used), total: Int(memory.total)) : nil)
        }
    }
}
