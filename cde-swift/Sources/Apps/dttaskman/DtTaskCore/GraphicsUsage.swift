import DtPanelCore
import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public struct GraphicsUsage: Equatable, Sendable {
    public var name: String
    /// Percent of the time that the card works.
    public var percent: Double
    /// Its own memory; nil when it uses that of the computer.
    public var memory: UsedAmount?

    public init(name: String, percent: Double, memory: UsedAmount? = nil) {
        self.name = name
        self.percent = percent
        self.memory = memory
    }
}

/// How busy the graphics cards are. There is no common interface: AMD has a
/// file with the percent, Intel one with the time asleep, NVIDIA a library.
struct GraphicsReader {
    var files = SystemFiles()
    var nvidia: NvidiaLibrary? = NvidiaLibrary.shared
    /// Milliseconds asleep of the Intel cards at the last reading.
    private var asleep: [String: (milliseconds: Int, time: Double)] = [:]

    /// The value of a sysctl, for FreeBSD: its graphics drivers come from
    /// Linux and show there what they have in /sys.
    private let setting: (String) -> String?

    init(files: SystemFiles = SystemFiles(), nvidia: NvidiaLibrary? = NvidiaLibrary.shared,
         setting: @escaping (String) -> String? = GraphicsReader.systemSetting) {
        self.files = files
        self.nvidia = nvidia
        self.setting = setting
    }

    static func systemSetting(_ name: String) -> String? {
        #if os(Linux)
        nil
        #else
        Sysctl.string(name)
        #endif
    }

    private func number(setting name: String) -> Int? {
        setting(name).flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    /// The cards of FreeBSD.
    private mutating func bsdCards(time: Double) -> [GraphicsUsage] {
        var result: [GraphicsUsage] = []
        for index in 0..<4 {
            let device = "sys.device.drmn\(index)."
            let asleep = ["sys.class.drm.card\(index).gt.gt0.rc6_residency_ms", "sys.class.drm.card\(index).power.rc6_residency_ms"]
            if let percent = number(setting: device + "gpu_busy_percent") {
                var memory: UsedAmount?
                if let used = number(setting: device + "mem_info_vram_used"), let total = number(setting: device + "mem_info_vram_total"),
                   total > 0 { memory = UsedAmount(used: used, total: total) }
                result.append(GraphicsUsage(name: "AMD", percent: Double(min(100, max(0, percent))), memory: memory))
            } else if let now = asleep.lazy.compactMap({ [self] in number(setting: $0) }).first,
                      let percent = usage("bsd\(index)", asleep: now, time: time) {
                result.append(GraphicsUsage(name: "Intel", percent: percent))
            }
        }
        return result
    }

    /// `time` in seconds, of any clock that does not jump.
    mutating func read(time: Double) -> [GraphicsUsage] {
        var result = (nvidia?.read() ?? []) + bsdCards(time: time)
        for card in files.names("/sys/class/drm") where card.hasPrefix("card") && card.dropFirst(4).allSatisfy(\.isNumber) {
            let device = "/sys/class/drm/\(card)/device"
            // Asking a sleeping card would wake it.
            let isSuspended = files.word(device + "/power/runtime_status") == "suspended"
            let hasPercent = files.exists(device + "/gpu_busy_percent")
            if hasPercent {
                if isSuspended {
                    result.append(GraphicsUsage(name: "AMD", percent: 0))
                } else if let percent = files.number(device + "/gpu_busy_percent") {
                    result.append(GraphicsUsage(name: "AMD", percent: Double(min(100, max(0, percent))), memory: amdMemory(device)))
                }
            } else if let percent = intelUsage(card, device: device, time: time) {
                result.append(GraphicsUsage(name: "Intel", percent: percent))
            }
        }
        return result
    }

    private func amdMemory(_ device: String) -> UsedAmount? {
        guard let used = files.number(device + "/mem_info_vram_used"), let total = files.number(device + "/mem_info_vram_total"),
              total > 0 else { return nil }
        return UsedAmount(used: used, total: total)
    }

    /// The part of the time in which the card did not sleep.
    private mutating func intelUsage(_ card: String, device: String, time: Double) -> Double? {
        let places = ["/sys/class/drm/\(card)/gt/gt0/rc6_residency_ms", "/sys/class/drm/\(card)/power/rc6_residency_ms",
                      device + "/tile0/gt0/gtidle/idle_residency_ms"]
        guard let now = places.lazy.compactMap({ [files] in files.number($0) }).first else { return nil }
        return usage(card, asleep: now, time: time)
    }

    private mutating func usage(_ card: String, asleep now: Int, time: Double) -> Double? {
        let old = asleep.updateValue((now, time), forKey: card)
        guard let old, time > old.time, now >= old.milliseconds else { return nil }
        return min(100, max(0, 100 - Double(now - old.milliseconds) / (time - old.time) / 10))
    }
}

extension SystemFiles {
    func exists(_ path: String) -> Bool { access(root + path, F_OK) == 0 }
}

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
