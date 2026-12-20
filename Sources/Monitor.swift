import Foundation
import IOKit
import IOKit.ps
import Darwin

// MARK: - SMC (works on Intel; Apple Silicon exposes no temp/fan keys -> nil -> N/A)
final class SMC {
    private var conn: io_connect_t = 0
    init?() {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleSMC"), &it) == KERN_SUCCESS else { return nil }
        let svc = IOIteratorNext(it); IOObjectRelease(it)
        guard svc != 0, IOServiceOpen(svc, mach_task_self_, 0, &conn) == KERN_SUCCESS else { return nil }
    }
    deinit { if conn != 0 { IOServiceClose(conn) } }
    private func key(_ s: String) -> UInt32 { var r: UInt32 = 0; for c in s.utf8 { r = (r << 8) | UInt32(c) }; return r }
    private func raw(_ name: String, cmd: UInt8, size: Int) -> [UInt8]? {
        struct D { var k: UInt32=0; var v=(UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0)); var pl: UInt16=0; var ki: UInt32=0
            var res: UInt8=0; var st: UInt8=0; var d8: UInt8=0; var d32: UInt32=0
            var b=(UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0)) }
        var i = D(); var o = D(); i.k = key(name); i.d8 = 9
        var sz = MemoryLayout<D>.size
        guard IOConnectCallStructMethod(conn, 2, &i, MemoryLayout<D>.size, &o, &sz) == KERN_SUCCESS, o.res == 0 else { return nil }
        let n = Int(o.ki & 0xff); guard n > 0, n <= 32 else { return nil }
        var i2 = D(); var o2 = D(); i2.k = key(name); i2.d8 = cmd; i2.d32 = UInt32(n)
        sz = MemoryLayout<D>.size
        guard IOConnectCallStructMethod(conn, 2, &i2, MemoryLayout<D>.size, &o2, &sz) == KERN_SUCCESS, o2.res == 0 else { return nil }
        _ = size
        return withUnsafeBytes(of: o2.b) { Array($0.prefix(n)) }
    }
    func temp(_ name: String) -> Double? {
        guard let b = raw(name, cmd: 5, size: 2), b.count == 2 else { return nil }
        let v = Double((UInt16(b[0]) << 8) | UInt16(b[1])) / 256.0
        return (v > -50 && v < 150) ? v : nil
    }
    func fpe2(_ name: String) -> Double? {
        guard let b = raw(name, cmd: 5, size: 2), b.count == 2 else { return nil }
        return Double((UInt16(b[0]) << 8) | UInt16(b[1]))
    }
    func fanCount() -> Int? {
        guard let b = raw("FNum", cmd: 5, size: 1), b.count == 1 else { return nil }
        return Int(b[0])
    }
}

// MARK: - System stats
final class Sys: ObservableObject {
    @Published var cpu = 0.0
    @Published var cpuUser = 0.0
    @Published var cpuSys = 0.0
    @Published var cores: [Double] = []
    @Published var memUsed = 0.0
    @Published var memTotal = 1.0
    @Published var memAvail = 0.0
    @Published var diskUsed = 0.0
    @Published var diskTotal = 1.0
    @Published var diskAvail = 0.0
    @Published var uptime = "--"
    @Published var batt = -1.0
    @Published var charging = false
    @Published var thermal = "Nominal"
    @Published var cpuTemp: Double?
    @Published var gpuTemp: Double?
    @Published var fans: [(String, Double)] = []
    @Published var interval = 2.0
    var barText: String {
        // ultra-compact so the item fits right of the notch next to other icons
        let c = String(format: "C%.0f R%.0f", cpu*100, memUsed/memTotal*100)
        if let t = cpuTemp { return c + String(format: " T%.0f", t) }
        return c
    }

    private var prevCPU: [UInt64]?; private var prevCores: [[UInt64]]?
    private var timer: Timer?
    private let smc = SMC()
    var onTick: (() -> Void)?

    init() { refresh(); start() }
    func start() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func refresh() {
        readCPU(); readMem(); readDisk(); readUptime(); readBattery(); readThermal()
        onTick?()
    }

    private func readCPU() {
        var nCPU: natural_t = 0; var info: processor_info_array_t?
        var nInfo: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &nCPU, &info, &nInfo) == KERN_SUCCESS, let p = info else { return }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: p), vm_size_t(nInfo) * vm_size_t(MemoryLayout<integer_t>.size)) }
        let per = Int(nInfo) / Int(nCPU)
        var tot = [UInt64](repeating: 0, count: 4); var coreTots = [[UInt64]]()
        for i in 0..<Int(nCPU) {
            let b = i * per
            let u = UInt64(p[b+0]), s = UInt64(p[b+1]), id = UInt64(p[b+2]), ni = UInt64(p[b+3])
            tot[0]+=u; tot[1]+=s; tot[2]+=id; tot[3]+=ni
            coreTots.append([u,s,id,ni])
        }
        if let pr = prevCPU {
            let d = zip(tot, pr).map { $0 - $1 }; let all = d.reduce(0,+)
            if all > 0 {
                cpu = Double(d[0]+d[1]+d[3]) / Double(all)
                cpuUser = Double(d[0]) / Double(all); cpuSys = Double(d[1]) / Double(all)
            }
        }
        prevCPU = tot
        if let pc = prevCores, pc.count == coreTots.count {
            cores = zip(coreTots, pc).map { c, pr in
                let d = zip(c, pr).map { $0 - $1 }; let all = d.reduce(0,+)
                return all > 0 ? Double(d[0]+d[1]+d[3]) / Double(all) : 0
            }
        } else { cores = [Double](repeating: 0, count: coreTots.count) }
        prevCores = coreTots
    }

    private func readMem() {
        var total: UInt64 = 0; var sz = MemoryLayout<UInt64>.size
        sysctlbyname("hw.memsize", &total, &sz, nil, 0)
        var vm = vm_statistics64(); var n = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &vm) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &n) } }
        guard kr == KERN_SUCCESS else { return }
        var ps = vm_size_t(0); host_page_size(mach_host_self(), &ps)
        let avail = UInt64(vm.free_count + vm.inactive_count + vm.speculative_count) * UInt64(ps)
        memTotal = Double(total); memAvail = Double(avail); memUsed = Double(total) - Double(avail)
    }

    private func readDisk() {
        if let a = try? FileManager.default.attributesOfFileSystem(forPath: "/"),
           let t = a[.systemSize] as? NSNumber, let f = a[.systemFreeSize] as? NSNumber {
            diskTotal = t.doubleValue; diskAvail = f.doubleValue; diskUsed = t.doubleValue - f.doubleValue
        }
    }

    private func readUptime() {
        var tv = timeval(); var sz = MemoryLayout<timeval>.size
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        guard sysctl(&mib, 2, &tv, &sz, nil, 0) == 0 else { return }
        let s = Int(Date().timeIntervalSince1970) - Int(tv.tv_sec)
        let d = s/86400, h = (s%86400)/3600, m = (s%3600)/60
        uptime = d > 0 ? "\(d)d \(h)h" : (h > 0 ? "\(h)h \(m)m" : "\(m)m")
    }

    private func readBattery() {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef],
              let d = list.first.flatMap({ IOPSGetPowerSourceDescription(blob, $0)?.takeUnretainedValue() as? [String: Any] }) else { batt = -1; return }
        if let cur = d[kIOPSCurrentCapacityKey as String] as? Int, let max = d[kIOPSMaxCapacityKey as String] as? Int, max > 0 {
            batt = Double(cur) / Double(max)
        }
        charging = (d[kIOPSIsChargingKey as String] as? Bool) ?? ((d[kIOPSPowerSourceStateKey as String] as? String) == kIOPSACPowerValue as String)
    }

    private func readThermal() {
        switch ProcessInfo.processInfo.thermalState {
        case .fair: thermal = "Fair"; case .serious: thermal = "Serious"; case .critical: thermal = "Critical"; default: thermal = "Nominal"
        }
        cpuTemp = smc?.temp("TC0P"); gpuTemp = smc?.temp("TG0P")
        if let n = smc?.fanCount(), n > 0 {
            var f: [(String, Double)] = []
            for i in 0..<min(n, 4) { if let r = smc?.fpe2("F\(i)Ac") { f.append(("Fan \(i)", r)) } }
            fans = f
        } else { fans = [] }
    }
}
