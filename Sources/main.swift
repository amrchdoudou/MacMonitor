import SwiftUI

let bg = Color(red: 0.09, green: 0.09, blue: 0.11)
let card = Color(red: 0.14, green: 0.14, blue: 0.17)
let accent = Color(red: 0.55, green: 0.48, blue: 1.0)
let dim = Color.gray

func gb(_ b: Double) -> String { b < 1e9 ? String(format: "%.0f MB", b/1e6) : String(format: "%.1f GB", b/1e9) }

struct Bar: View {
    var pct: Double; var color = accent
    var body: some View {
        GeometryReader { g in
            Capsule().fill(Color.white.opacity(0.1))
            Capsule().fill(color).frame(width: g.size.width * min(max(pct,0),1))
        }.frame(height: 6)
    }
}

struct Row: View {
    var k: String; var v: String
    var body: some View {
        HStack { Text(k).foregroundColor(dim); Spacer(); Text(v).monospaced().fontWeight(.semibold) }
            .font(.system(size: 12))
    }
}

struct Section: View {
    var title: String; var pct: Double; var value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack { Text(title).font(.system(size: 12, weight: .bold)); Spacer(); Text(value).monospaced().font(.system(size: 12, weight: .bold)) }
            Bar(pct: pct)
        }.padding(10).background(card).cornerRadius(10)
    }
}

struct Dashboard: View {
    @ObservedObject var s: Sys
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("MacMonitor").font(.system(size: 14, weight: .bold))
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }.buttonStyle(.link).font(.system(size: 11))
            }
            Section(title: "CPU", pct: s.cpu, value: String(format: "%.0f%%", s.cpu*100))
            VStack(alignment: .leading, spacing: 4) {
                Row(k: "User", v: String(format: "%.1f%%", s.cpuUser*100))
                Row(k: "System", v: String(format: "%.1f%%", s.cpuSys*100))
                if !s.cores.isEmpty {
                    Text("Cores").foregroundColor(dim).font(.system(size: 11))
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 4) {
                        ForEach(s.cores.indices, id: \.self) { i in
                            Text(String(format: "%.0f%%", s.cores[i]*100)).monospaced().font(.system(size: 10))
                                .frame(maxWidth: .infinity).padding(3).background(card).cornerRadius(6)
                        }
                    }
                }
            }.padding(10).background(card).cornerRadius(10)
            Section(title: "RAM", pct: s.memUsed/s.memTotal, value: "\(gb(s.memUsed)) / \(gb(s.memTotal))")
            VStack(spacing: 4) {
                Row(k: "Available", v: gb(s.memAvail))
                Row(k: "Pressure", v: "N/A")
            }.padding(10).background(card).cornerRadius(10)
            Section(title: "Disk", pct: s.diskUsed/s.diskTotal, value: "\(gb(s.diskUsed)) / \(gb(s.diskTotal))")
            VStack(spacing: 4) {
                Row(k: "CPU Temp", v: s.cpuTemp.map { String(format: "%.0f°C", $0) } ?? "N/A")
                Row(k: "GPU Temp", v: s.gpuTemp.map { String(format: "%.0f°C", $0) } ?? "N/A")
                Row(k: "Thermal State", v: s.thermal)
                if s.fans.isEmpty { Row(k: "Fans", v: "N/A (fanless)") }
                else { ForEach(s.fans, id: \.0) { f in Row(k: f.0, v: String(format: "%.0f RPM", f.1)) } }
            }.padding(10).background(card).cornerRadius(10)
            VStack(spacing: 4) {
                Row(k: "Battery", v: s.batt < 0 ? "N/A" : String(format: "%.0f%%%@", s.batt*100, s.charging ? " ⚡" : ""))
                Row(k: "Uptime", v: s.uptime)
            }.padding(10).background(card).cornerRadius(10)
            HStack {
                Text("Refresh").foregroundColor(dim).font(.system(size: 11))
                Picker("", selection: $s.interval) {
                    Text("2s").tag(2.0); Text("5s").tag(5.0)
                }.pickerStyle(.segmented).frame(width: 100)
                .onChange(of: s.interval) { _ in s.start() }
                Spacer()
            }
        }.padding(12).frame(width: 300).background(bg).preferredColorScheme(.dark)
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    var item: NSStatusItem!
    let popover = NSPopover()
    let s = Sys()
    func applicationDidFinishLaunching(_ n: Notification) {
        popover.contentViewController = NSHostingController(rootView: Dashboard(s: s))
        popover.behavior = .transient
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "com.doudou.MacMonitor"
        s.onTick = { [weak self] in DispatchQueue.main.async { self?.paint() } }
        paint()
        item.button?.action = #selector(toggle(_:))
        item.button?.target = self
        if let dbg = ProcessInfo.processInfo.environment["MACMONITOR_DEBUG"], dbg == "popover" || dbg == "frame" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let self, let b = self.item.button, let w = b.window else { return }
                let f = w.convertToScreen(NSRect(origin: b.frame.origin, size: b.frame.size))
                try? "CGRect(x:\(f.origin.x),y:\(f.origin.y),w:\(f.size.width),h:\(f.size.height))".write(toFile: "/tmp/mmframe.txt", atomically: true, encoding: .utf8)
                if dbg == "popover" { self.popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY) }
            }
        }
    }
    func paint() {
        item.button?.attributedTitle = NSAttributedString(string: s.barText, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold)
        ])
    }
    @objc func toggle(_ b: NSStatusBarButton) {
        if popover.isShown { popover.performClose(nil) }
        else { popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY) }
    }
}

if ProcessInfo.processInfo.environment["MACMONITOR_DEBUG"] != nil {
    let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 324, height: 640),
                     styleMask: [.titled, .closable], backing: .buffered, defer: false)
    w.title = "MacMonitor Debug"
    w.contentViewController = NSHostingController(rootView: Dashboard(s: Sys()))
    w.center(); w.makeKeyAndOrderFront(nil)
}
let app = NSApplication.shared
let del = Delegate()
app.delegate = del
app.run()
