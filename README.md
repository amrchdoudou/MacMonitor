# MacMonitor

Tiny native macOS menu bar system monitor. Swift + SwiftUI, no dependencies. ~300 KB binary, 1 timer.

## Display

Menu bar: `CPU 14% | RAM 78%` (refreshes every 2s). Click for the dashboard: CPU (total, user, system, per-core), RAM (used/total, available), Disk (used/total), temperatures, fans, thermal state, battery, uptime, refresh interval (2s/5s), Quit.

## Honest sensor report (MacBook Air M2, verified by probing)

- ✅ CPU total/user/system/per-core — `host_processor_info`
- ✅ RAM used/available/total — `host_statistics64` + `hw.memsize`
- ✅ Disk used/available/total — `FileManager`
- ✅ Uptime — `kern.boottime`
- ✅ Battery % + charging — `IOPowerSources`
- ✅ Thermal state (Nominal/Fair/Serious/Critical) — `ProcessInfo`
- ❌ CPU/GPU die temperature — **N/A**: all SMC keys fail on Apple Silicon, no battery temp sensor; no public unprivileged API exists. Shown as N/A, never faked.
- ❌ Fans — **N/A (fanless)**: Air M2 has no fan; SMC `FNum` unreadable.
- ❌ Memory pressure level — **N/A**: no public API.

## Build

```sh
./build.sh          # builds MacMonitor.app (arm64, macOS 13.0+)
```

Open `MacMonitor.app` in Finder to run. Auto-start at login via `~/Library/LaunchAgents/com.doudou.MacMonitor.plist` (installed; relaunches on crash).

## Notes

- If the menu bar is full (notched Macs clip extra icons), free a slot: System Settings → Control Center → turn off a menu bar item you don't need.
- `MACMONITOR_DEBUG=1` opens the dashboard in a window (for screenshots).
