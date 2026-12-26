import AppKit
import CoreAudio
import IOKit.ps

/// What the cat notices about the laptop.
struct Senses: Equatable {
    var hot = false         // CPU busy for a while
    var tired = false       // battery low and not charging
    var music = false       // a music app is playing
}

/// Turns a jumpy reading into a steady yes/no: it must stay past a limit for a while to flip.
struct Gate {
    let on: Double, off: Double, onAfter: Double, offAfter: Double
    private(set) var isOn = false
    private var held = 0.0

    init(on: Double, off: Double, onAfter: Double, offAfter: Double) {
        (self.on, self.off, self.onAfter, self.offAfter) = (on, off, onAfter, offAfter)
    }

    mutating func feed(_ value: Double, dt: Double) -> Bool {
        held = (isOn ? value < off : value > on) ? held + dt : 0
        if held >= (isOn ? offAfter : onAfter) { isOn.toggle(); held = 0 }
        return isOn
    }
}

/// Polls the laptop off the main thread. Nothing here needs a permission prompt or listens to audio.
final class Laptop {
    /// Only music apps count, so calls and videos do not set the cat dancing.
    static let musicApps = ["com.spotify.client", "com.apple.Music", "com.tidal.desktop", "com.deezer.deezer-desktop", "com.coppertino.Vox"]

    private let queue = DispatchQueue(label: "deskcat.senses", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var lastTicks: (busy: Double, all: Double)?
    private var heat = Gate(on: 0.65, off: 0.45, onAfter: 6, offAfter: 4)
    private var song = Gate(on: 0.5, off: 0.5, onAfter: 1, offAfter: 3)

    func start(_ report: @escaping (Senses) -> Void) {
        let step = 1.5
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: step, leeway: .milliseconds(300))
        t.setEventHandler { [self] in
            var s = Senses()
            s.hot = heat.feed(cpuLoad(), dt: step)
            s.tired = Self.battery().map { $0.level <= 0.2 && !$0.pluggedIn } ?? false
            s.music = song.feed(Self.appsPlayingSound().contains { app in Self.musicApps.contains { app.hasPrefix($0) } } ? 1 : 0, dt: step)
            DispatchQueue.main.async { report(s) }
        }
        t.resume()
        timer = t
    }

    /// Share of all cores in use since the last call, 0...1.
    func cpuLoad() -> Double {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard ok == KERN_SUCCESS else { return 0 }
        let t = info.cpu_ticks      // user, system, idle, nice
        let busy = Double(t.0) + Double(t.1) + Double(t.3), all = busy + Double(t.2)
        defer { lastTicks = (busy, all) }
        guard let last = lastTicks, all > last.all else { return 0 }
        return (busy - last.busy) / (all - last.all)
    }

    static func battery() -> (level: Double, pluggedIn: Bool)? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let d = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let now = d[kIOPSCurrentCapacityKey] as? Double, let full = d[kIOPSMaxCapacityKey] as? Double, full > 0 else { continue }
            return (now / full, d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
        }
        return nil
    }

    /// Bundle ids of apps with sound output running. Needs macOS 14.2; empty before that.
    static func appsPlayingSound() -> [String] {
        guard #available(macOS 14.2, *) else { return [] }
        func address(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
            .init(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        }
        var at = address(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &at, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &at, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size).compactMap { id in
            var running: UInt32 = 0, n = UInt32(MemoryLayout<UInt32>.size)
            var a = address(kAudioProcessPropertyIsRunningOutput)
            guard AudioObjectGetPropertyData(id, &a, 0, nil, &n, &running) == noErr, running != 0 else { return nil }
            var name: Unmanaged<CFString>?
            n = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            a = address(kAudioProcessPropertyBundleID)
            guard AudioObjectGetPropertyData(id, &a, 0, nil, &n, &name) == noErr else { return nil }
            return name?.takeRetainedValue() as String?
        }
    }
}
