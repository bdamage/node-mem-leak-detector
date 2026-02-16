# Node Memory Leak Detector

A macOS 14+ SwiftUI application with WidgetKit widget that monitors running Node.js processes, tracks RSS memory usage, detects potential memory leaks, and sends notifications when leaks are suspected.

## Features

- **Process Detection**: Automatically detects running Node.js processes using native macOS APIs (`proc_listpids`, `proc_pidpath`, `proc_pidinfo`)
- **Memory Monitoring**: Tracks Resident Set Size (RSS) memory for each Node.js process
- **Leak Detection**: Heuristic-based memory leak detection with configurable sensitivity
- **Notifications**: macOS notifications when memory leaks are suspected
- **Widget**: WidgetKit widget showing process list, total memory, and sparkline history
- **History Storage**: Rolling 24-hour time series with bounded storage (288 points per process)

## Project Structure

```
NodeMemLeakDetector/
├── NodeMemLeakDetector/           # Main app target
│   ├── NodeMemLeakDetectorApp.swift
│   ├── AppState.swift
│   ├── ContentView.swift
│   ├── SettingsView.swift
│   ├── Info.plist
│   ├── NodeMemLeakDetector.entitlements
│   └── Shared/                    # Shared code (also used by widget)
│       ├── Models.swift
│       ├── ProcessScanner.swift
│       ├── AppGroupSnapshotStore.swift
│       ├── RingBuffer.swift
│       ├── LeakDetector.swift
│       ├── NotificationManager.swift
│       └── SparklineView.swift
│
└── NodeMemWidgetExtension/        # Widget extension target
    ├── NodeMemWidget.swift
    ├── Info.plist
    └── NodeMemWidgetExtension.entitlements
```

## Build Instructions

### Prerequisites

- macOS 14.0 (Sonoma) or later
- Xcode 15.0 or later
- Apple Developer account (for App Groups and code signing)

### Setup Steps

1. **Create Xcode Project**

   Open Xcode and create a new macOS App project:
   - Product Name: `NodeMemLeakDetector`
   - Organization Identifier: `com.nodemem`
   - Interface: SwiftUI
   - Language: Swift
   - Minimum Deployment: macOS 14.0

2. **Add Widget Extension Target**

   - File → New → Target
   - Select "Widget Extension"
   - Product Name: `NodeMemWidgetExtension`
   - Uncheck "Include Configuration Intent"

3. **Configure App Groups**

   For **both** targets (main app and widget extension):
   - Select target → Signing & Capabilities
   - Click "+ Capability"
   - Add "App Groups"
   - Add group: `group.com.nodemem.leakdetector`

4. **Add User Notifications Capability**

   For the **main app target only**:
   - Select target → Signing & Capabilities
   - Click "+ Capability"
   - Add "Push Notifications" (enables User Notifications)

5. **Copy Source Files**

   Copy the provided Swift files to their respective targets:
   - Main app files go to `NodeMemLeakDetector/`
   - Shared files go to `NodeMemLeakDetector/Shared/` (ensure they're in both targets)
   - Widget files go to `NodeMemWidgetExtension/`

6. **Configure Target Membership**

   The `Shared/` folder files must be included in **both** targets:
   - Select each file in Shared/
   - In File Inspector, check both targets under "Target Membership"

7. **Update Entitlements**

   Replace the generated entitlements files with the provided ones:
   - `NodeMemLeakDetector.entitlements`
   - `NodeMemWidgetExtension.entitlements`

8. **Build and Run**

   - Select the main app scheme
   - Build (⌘B) and Run (⌘R)

### Code Signing

For local development:
- Use "Automatically manage signing"
- Ensure your Apple ID is added in Xcode preferences

For distribution:
- Use a proper provisioning profile with App Groups capability
- Sign with Developer ID for notarization

## Configuration

### Settings

- **Auto Refresh Interval**: 1, 2, 5, 10, 15, 30, or 60 minutes between samples
- **Sensitivity**: Low, Medium, or High leak detection sensitivity
- **Launch at Login**: Start monitor automatically when signing in
- **Notifications**: Enable/disable leak notifications
- **Quiet Hours**: Set hours when notifications are suppressed

## Production Readiness

### Operational hardening included

- **Schema versioning + migration**: snapshot storage now includes a schema version and migrates legacy snapshots automatically.
- **Sensitive label redaction**: process labels are sanitized to avoid storing obvious secrets/tokens in history.
- **Launch at login**: optional startup behavior exposed in settings.
- **Release scripts**: archive/export and notarization helpers included.

### Build a release app

1. Ensure signing is configured for **Developer ID Application** in Xcode.
2. Run:

   ```bash
   chmod +x scripts/build-release.sh scripts/notarize-release.sh
   scripts/build-release.sh
   ```

3. Release export will be in `build/release/NodeMemLeakDetector.app`.

### Notarize for distribution

1. Set credentials in environment:

   ```bash
   export AC_USERNAME="your-apple-id@example.com"
   export AC_TEAM_ID="YOURTEAMID"
   export AC_PASSWORD="app-specific-password"
   ```

2. Submit + staple:

   ```bash
   scripts/notarize-release.sh
   ```

### Daily-use recommendations

- Keep **Launch at Login** enabled.
- Keep auto refresh at 2–5 minutes for active monitoring.
- Use quiet hours to reduce noise.
- Verify Notification permission remains allowed in System Settings.

### Local preflight (recommended before pushing changes)

Run:

```bash
chmod +x scripts/preflight-local.sh
scripts/preflight-local.sh
```

This runs a quick secret-pattern scan and a Debug build sanity check.

### Leak Detection Thresholds

| Sensitivity | Net Growth | Growth % | Slope (MB/min) | Max Drop Ratio |
|-------------|------------|----------|----------------|----------------|
| Low         | ≥300 MB    | ≥50%     | ≥2.5           | ≤15%           |
| Medium      | ≥200 MB    | ≥30%     | ≥1.5           | ≤20%           |
| High        | ≥100 MB    | ≥20%     | ≥1.0           | ≤25%           |

### How Leak Detection Works

A process is flagged as a potential memory leak when **ALL** conditions are met:

1. **Net Growth**: Memory has increased by threshold amount OR percentage
2. **Slope**: Consistent positive growth rate (MB per minute)
3. **Drop Ratio**: Memory decreases in minimal intervals (indicates no GC/release)

**Critical** status requires:
- Higher growth (≥500 MB)
- Higher slope (≥3.0 MB/min)
- Sustained over multiple evaluation cycles (≥3 consecutive)

## Architecture

### Data Flow

```
┌─────────────────┐     ┌─────────────────┐
│   Host App      │────▶│  App Group      │◀────┌─────────────────┐
│   (Main)        │     │  (JSON Store)   │     │   Widget        │
└─────────────────┘     └─────────────────┘     └─────────────────┘
        │                        │
        │ refresh()              │ load()
        ▼                        │
┌─────────────────┐              │
│ ProcessScanner  │              │
│ (proc_* APIs)   │              │
└─────────────────┘              │
        │                        │
        │ processes              │
        ▼                        │
┌─────────────────┐     ┌─────────────────┐
│ LeakDetector    │────▶│ Notification    │
│ (Heuristics)    │     │ Manager         │
└─────────────────┘     └─────────────────┘
```

### Storage

- **Location**: App Group container (`group.com.nodemem.leakdetector`)
- **Format**: JSON encoded `Snapshot` struct
- **Bounds**: 
  - Max 288 samples per PID (24h @ 5 min)
  - Max 288 samples for total RSS history
  - Stale PIDs cleaned after 2 hours grace period

## Troubleshooting

### Common Issues

**"No Node.js Processes" when processes are running**
- Ensure the app has necessary permissions
- The process detection uses `proc_*` APIs which may be restricted
- Try running the app with elevated privileges for testing

**Widget not updating**
- Check that App Groups are configured identically in both targets
- Verify the group identifier matches: `group.com.nodemem.leakdetector`
- Widget timeline updates every 5 minutes

**Notifications not appearing**
- Grant notification permission in System Settings
- Check that quiet hours are not active
- Verify `notificationsEnabled` is true in settings

### Debug Logging

The app prints debug information to console:
- `ProcessScanner: ...` - Process detection issues
- `AppGroupSnapshotStore: ...` - Storage read/write issues
- `NotificationManager: ...` - Notification issues

## License

MIT License - See LICENSE file for details.

## Contributing

Contributions welcome! Please open an issue or submit a pull request.
