# DeskTag — System Design Document

## 1. Overview

**DeskTag** is a lightweight, native macOS menu bar utility (`LSUIElement`) that lets users assign custom names and color tags to macOS virtual desktops (Spaces), displays a click-through HUD overlay immediately upon switching desktops, and floats modern glass labels over Apple's Mission Control desktop list—all without disabling System Integrity Protection (SIP).

### Goals
- **Zero-latency feedback**: Show the target desktop's name right as the desktop slide animation begins, rather than waiting ~300–400ms for macOS's transition to complete.
- **Frictionless renaming**: Allow inline renaming of the current desktop or any desktop across multiple displays in 1–2 seconds via menu bar popover or a global hotkey (`⌃⌥R`).
- **Multi-monitor first**: Independently track Space lists and active Spaces per physical display, routing overlays to the exact display that switched.
- **Stock macOS compatibility**: Operate with SIP enabled, requiring zero permissions for core HUD/menu bar features and only opt-in Accessibility permission for Mission Control labels and pre-animation event prediction.
- **Minimal resource footprint**: Pure AppKit + SwiftUI executable with no external dependencies, no background daemons, and near-zero idle CPU.

### Non-Goals
- **Window tiling / workspace replacement**: DeskTag augments native macOS Spaces rather than replacing them (unlike `yabai` or `FlashSpace`).
- **Mac App Store sandboxing**: Because Apple provides no public API to enumerate Spaces or map Space IDs to displays, DeskTag uses read-only private CoreGraphics/SkyLight symbols (`CGSCopyManagedDisplaySpaces`, `CGSGetActiveSpace`) and targets direct distribution (DMG / Homebrew / GitHub).
- **Cloud sync or analytics**: All state is persisted locally in `UserDefaults`; zero network access.

---

## 2. High-Level Architecture

DeskTag follows a single-process, `@MainActor`-isolated **Coordinator + Services + Views** architecture. `DeskTagApp` acts as the composition root, wiring system monitors, predictors, persistence, and UI controllers together without introducing circular dependencies.

```mermaid
flowchart TD
    subgraph System["macOS System Layers"]
        CGS["SkyLight / CoreGraphics<br/>(CGSCopyManagedDisplaySpaces, CGSGetActiveSpace)"]
        WS["NSWorkspace<br/>(activeSpaceDidChangeNotification)"]
        HID["CGEventTap (listenOnly)<br/>(⌃←/→, ⌃1-9, DockSwipe)"]
        AX["Accessibility API (AXUIElement)<br/>(Dock.app & WindowManager.app)"]
        Carbon["Carbon Event Manager<br/>(RegisterEventHotKey)"]
    end

    subgraph Services["Services (@MainActor)"]
        Monitor["SpaceMonitor"]
        Predictor["SpaceSwitchPredictor"]
        Store["SpaceStore"]
        Settings["AppSettings"]
        HotKey["HotKeyManager"]
    end

    subgraph Coordinator["Composition Root"]
        App["DeskTagApp (NSApplicationDelegate)"]
    end

    subgraph UI["Presentation Layer"]
        HUD["HUDController + HUDView<br/>(NSPanel per display)"]
        MC["MissionControlOverlayController<br/>(NSPanel per desktop pill)"]
        MB["MenuBarController + PopoverView<br/>(NSStatusItem + NSPopover)"]
        SetWin["SettingsView<br/>(NSWindow TabView)"]
    end

    CGS --> Monitor
    WS --> Monitor
    HID --> Predictor
    Carbon --> HotKey
    AX --> MC

    Monitor --> App
    Predictor --> App
    HotKey --> App
    Store --> App
    Settings --> App

    App --> HUD
    App --> MC
    App --> MB
    App --> SetWin

    Monitor -.-> Predictor
    Monitor -.-> MC
    Store -.-> MC
    Store -.-> MB
    Settings -.-> MC
    Settings -.-> MB
```

### Module Map

| Layer | File | Responsibility |
| :--- | :--- | :--- |
| **Entry / Coordinator** | `Sources/DeskTag/DeskTagApp.swift` | App lifecycle (`NSApplication.setActivationPolicy(.accessory)`), event routing, prediction deduplication, Settings window lifecycle. |
| **Models** | `Sources/DeskTag/Models/SpaceInfo.swift` | Immutable value types: `SpaceInfo`, `DisplaySpaces`, `SpaceMetadata`, `SpaceColor`. |
| **Models** | `Sources/DeskTag/Models/AppSettings.swift` | `ObservableObject` persisted in `UserDefaults` covering Overlay, Mission Control, Menu Bar, HotKey, and `SMAppService` Launch at Login. |
| **Services** | `Sources/DeskTag/Services/SpaceMonitor.swift` | SkyLight/CGS Space enumeration, `NSScreen` UUID matching, per-display diffing, 50ms fast poll + `NSWorkspace` observer. |
| **Services** | `Sources/DeskTag/Services/SpaceStore.swift` | JSON-encoded `[String: SpaceMetadata]` persistence, live editing helpers, stale-key pruning. |
| **Services** | `Sources/DeskTag/Services/SpaceSwitchPredictor.swift` | Listen-only `CGEventTap` predicting desktop switches at 0ms before macOS finishes animating. |
| **Services** | `Sources/DeskTag/Services/HotKeyManager.swift` | Carbon `RegisterEventHotKey` global shortcut (zero Accessibility permission required). |
| **UI** | `Sources/DeskTag/UI/HUDController.swift`, `HUDView.swift` | Click-through, non-activating `NSPanel` HUD with per-display pooling and `NSHostingView` reuse. |
| **UI** | `Sources/DeskTag/UI/MissionControlOverlayController.swift` | AX tree scanner for `Dock`/`WindowManager` + floating frosted-glass `Capsule` pills over Mission Control. |
| **UI** | `Sources/DeskTag/UI/MenuBarController.swift`, `PopoverView.swift` | `NSStatusItem` live label + transient `NSPopover` with inline editing for all displays. |
| **UI** | `Sources/DeskTag/UI/SettingsView.swift` | 5-tab native macOS settings UI (Overlay, Mission Control, Desktops, Menu Bar, General). |

---

## 3. Deep-Dive: Key Design Decisions & Engineering Tradeoffs

### 3.1 Space Enumeration & Stable Persistence Keys (`SpaceMonitor` & `SpaceStore`)

macOS does not expose public APIs for listing virtual desktops or their persistent identifiers. `SpaceMonitor` bridges four private CoreGraphics/SkyLight functions via `@_silgen_name`:
- `CGSMainConnectionID()`
- `CGSCopyManagedDisplaySpaces(_:)` — returns an array of per-display dictionaries containing `"Display Identifier"`, `"Current Space"`, and `"Spaces"`.
- `CGSGetActiveSpace(_:)` — returns the active `CGSSpaceID` (`UInt64`).
- `CGSCopyActiveMenuBarDisplayIdentifier(_:)` — identifies which display owns the active menu bar.

**Key design detail — Handling Space 1's Empty UUID Quirk:**
On macOS, every user-created Space has a stable `uuid` string (e.g., `"F882B8CA-..."`), **except** the original Desktop 1 (`ManagedSpaceID = 1`), whose `uuid` field is `""` (empty string). Keying solely on `uuid` would collide or fail to persist names for Desktop 1. DeskTag constructs a deterministic composite key:
```swift
let stableKey = uuid.isEmpty ? "id:\(managedID)" : "uuid:\(uuid)"
```

**Display Correlation:**
Each entry in `CGSCopyManagedDisplaySpaces` carries a `"Display Identifier"` UUID string. `SpaceMonitor` correlates this to AppKit's `NSScreen` by reading `NSScreenNumber` (`CGDirectDisplayID`) and converting it via public `CGDisplayCreateUUIDFromDisplayID` + `CFUUIDCreateString`.

**Full-Screen vs. Regular Desktops:**
Spaces with `type != 0` are macOS Full-Screen app spaces. Desktop indices (`1, 2, 3…`) are assigned exclusively across regular desktops (`type == 0`) per display so indices always match Apple's `"Desktop N"` numbering.

---

### 3.2 Zero-Latency Switch Detection (`SpaceSwitchPredictor` + `SpaceMonitor`)

A central UX challenge on macOS is that `NSWorkspace.activeSpaceDidChangeNotification` only fires **after** macOS completes its ~300–400ms desktop slide animation (and `CGSGetActiveSpace` also commits late in the transition).

DeskTag solves this with a **three-tier detection pipeline with deduplication**:

```mermaid
sequenceDiagram
    participant User
    participant EventTap as SpaceSwitchPredictor<br/>(CGEventTap .listenOnly)
    participant App as DeskTagApp
    participant HUD as HUDController
    participant Monitor as SpaceMonitor<br/>(CGS + NSWorkspace)

    User->>EventTap: Presses ⌃→ or 3-finger swipe (t = 0ms)
    EventTap->>App: onPredictedSwitch(display, Desktop N+1)
    App->>App: Record lastShownPredictionByDisplay[display]
    App->>HUD: show(Desktop N+1) immediately (t ≈ 2ms)
    Note over User,HUD: macOS slide animation plays (~350ms)<br/>HUD is already visible on top of slide
    Monitor->>App: onSpacesChanged(display, Desktop N+1) (t ≈ 350ms)
    App->>App: Matches prediction within 1.5s window → skip re-show
```

1. **Tier 1 — Predictive Trigger (0ms, `SpaceSwitchPredictor`)**:
   - Uses `CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, ...)`.
   - Why `CGEventTap` instead of `NSEvent.addGlobalMonitorForEvents`? WindowServer/Dock consumes system-reserved shortcuts (`⌃←`, `⌃→`, `⌃1`–`⌃9`) and fluid trackpad dock swipes (`CGEventType(rawValue: 29)`) *before* AppKit global monitors see them. A `.headInsertEventTap` receives them first, and `.listenOnly` guarantees it can never block or stall system input.
   - **Rapid-switch chaining**: Maintains `predictedSpaceByDisplay` with a `0.85s` TTL. Pressing `⌃→` three times rapidly steps immediately from `Desktop 1 → 2 → 3 → 4` without waiting for any animation to finish.
   - **Auto-recovery**: If Accessibility permission is granted after launch, a 2s timer installs the tap automatically without requiring an app restart. If macOS disables the tap due to timeout, the callback immediately re-enables it.
2. **Tier 2 — Fast CGS Poll (50ms, `SpaceMonitor`)**:
   - Reads `CGSGetActiveSpace(cid)` (a single integer IPC call) on a `0.05s` timer (`tolerance: 0.015s`). Only calls `CGSCopyManagedDisplaySpaces` when the active space ID actually changes.
3. **Tier 3 — Authoritative `NSWorkspace` Notification (`SpaceMonitor`)**:
   - Catches secondary-monitor switches, Mission Control clicks, and space reorders.
   - `DeskTagApp` deduplicates confirmed switches against `lastShownPredictionByDisplay` (1.5s window): if the predicted space matches, no duplicate animation or timer reset occurs; if the user aborted a swipe or clicked a different space, the HUD immediately corrects itself.

---

### 3.3 Click-Through Non-Activating HUD (`HUDController` & `HUDView`)

The switch banner must never steal keyboard focus, block mouse clicks, or get swept into Exposé/Mission Control.

- **Window Configuration**:
  - `NSPanel` with `styleMask: [.borderless, .nonactivatingPanel]`, `isFloatingPanel = true`, `level = .statusBar`, `ignoresMouseEvents = true`, `hidesOnDeactivate = false`.
  - `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]`.
- **Zero-Allocation Rapid-Swipe Reuse**:
  - `panelsByScreenKey: [String: HUDPanelEntry]` retains both the `NSPanel` and its `NSHostingView<HUDView>` per display.
  - Subsequent switches mutate `existingHosting.rootView = hudView` in place, cancel any pending fade-out `DispatchWorkItem`, and reset the dismiss timer—eliminating `NSHostingView` teardown flicker during rapid swipes.
- **Multi-Monitor Routing**:
  - Configurable via `MultiMonitorMode`: `changedDisplay` (default—targets the exact monitor whose space changed), `activeDisplay` (monitor containing cursor), or `allDisplays`.

---

### 3.4 Mission Control Labels Without Disabling SIP (`MissionControlOverlayController`)

Apple's Mission Control renders `"Desktop 1"`, `"Desktop 2"`, … inside system processes (`Dock.app` / `WindowManager.app`) with no customization API. Modifying those strings in-place requires disabling SIP and injecting code into `Dock.app`.

Instead, DeskTag uses an **Accessibility-driven floating overlay**:

1. **Dual-Process AX Discovery**:
   - Newer macOS versions migrated Mission Control's Accessibility hierarchy from `com.apple.dock` to `com.apple.WindowManager`. DeskTag scans both processes (both `kAXChildrenAttribute` and `kAXWindowsAttribute`) for `mc` / `mc.display` / `AXExposeGroup` roots.
   - **Idle fast-path**: When Mission Control is closed, Dock's only top-level child is the Dock icon `AXList` (empty identifier/subrole), which is skipped in O(1) without descending.
2. **Adaptive Polling**:
   - `0.20s` when Mission Control is closed → `0.08s` while Mission Control is open, so hovering the top Spaces Bar to expand thumbnails from collapsed (`40px`) to expanded (`~130px`) smoothly repositions every pill in real time.
   - Immediately hides all panels when Mission Control closes or `SpaceMonitor.onSpacesChanged` fires.
3. **Coordinate Conversion & macOS `WindowManager` Layout Quirks**:
   - Accessibility (`AXPosition`/`AXSize`) uses Quartz top-left origin coordinates relative to the primary display; AppKit `NSWindow` uses bottom-left origin:
     $$\text{appKitY} = H_{\text{primary}} - (\text{axY} + \text{axHeight})$$
   - Empirical AX tree inspection on macOS 27 revealed two non-obvious `WindowManager` quirks:
     1. Each `Desktop N` `AXButton` reports `AXPosition.x` at the **horizontal visual center** of the thumbnail (not its left edge)—verified because the midpoint of Desktop 4 and Desktop 5's `AXPosition.x` equals `screenWidth / 2`.
     2. Each `AXButton`'s `AXSize` (`190×129`) extends below the actual Spaces Bar. Anchoring vertical placement to the parent `mc.spaces` container (`barRect.minY + 5` when expanded, `barRect.midY` when collapsed) yields pixel-accurate alignment in both states.
4. **Window Layering & Visual Design**:
   - Uses `level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.assistiveTechHighWindow)))` combined with `.stationary` so pills render cleanly above Mission Control without being scaled into Exposé.
   - Renders frosted-glass `Capsule` pills (`NSVisualEffectView` + subtle top-to-bottom specular gradient border + active desktop accent dot) sized dynamically via `NSHostingView.fittingSize` with `10pt` panel padding to avoid shadow clipping.

---

### 3.5 Concurrency, State Management & Toolchain Constraints

- **Strict `@MainActor` Isolation**: All services, stores, and controllers run on `@MainActor`. Because every trigger (`NSWorkspace`, `RunLoop` timers, `CGEventTap` on main RunLoop, Carbon hotkeys) delivers callbacks on the main thread, `MainActor.assumeIsolated` is used instead of spawning unnecessary async `Task` hops—eliminating race conditions and minimizing latency.
- **Zero `@State` Macro Dependency**: On macOS 27 Command Line Tools (without full Xcode installed), SwiftUI's `@State` macro requires the external `SwiftUIMacros` compiler plugin which is absent from CLT. All views bind directly to `@ObservedObject` / `@StateObject` + SwiftUI `Binding`s, which keeps the build 100% compatible with plain `swift build` via Command Line Tools and ensures the menu bar popover and Settings window stay synchronized in real time.
- **Edit-Friendly Persistence**: `SpaceStore.setName(_:for:trim:)` preserves trailing spaces while typing (`trim: false`) so multi-word names like `"FitAbode - web"` don't fight the cursor, while `customName(for:)` trims on read and submit.

---

## 4. Security, Permissions & Privacy Model

| Feature | Required Permission | Mechanism | Privacy / Safety Notes |
| :--- | :--- | :--- | :--- |
| Core Switch HUD & Menu Bar | **None** | `NSWorkspace` + read-only CGS Space queries | No screen capture, no input monitoring. |
| Quick Rename Shortcut (`⌃⌥R`) | **None** | Carbon `RegisterEventHotKey` | OS only delivers the single registered hotkey. |
| Pre-Animation Switch Predictor | **Accessibility** (opt-in) | `.listenOnly` `CGEventTap` | Strictly read-only; inspects only `Control`+Arrow/Digit keycodes and DockSwipe gesture deltas; never logs, stores, or modifies events. |
| Mission Control Labels | **Accessibility** (opt-in) | `AXUIElement` on `Dock` / `WindowManager` | Reads only Space bar container and `"Desktop N"` button bounds/titles; never inspects user app windows or content. |

**Code Signing & TCC Note:**
`scripts/build_app.sh` ad-hoc signs `DeskTag.app` (`codesign --force --deep --sign -`). Rebuilding changes the binary's CDHash, which causes macOS TCC to require re-toggling Accessibility permission. For public distribution, signing with a consistent **Apple Developer ID** certificate + notarization preserves TCC grants across app updates and enables `SMAppService.mainApp` Launch at Login reliably.

---

## 5. Performance & Resource Characteristics

- **Memory**: Lightweight native Swift binary (~25–40 MB RSS including SwiftUI/AppKit frameworks).
- **Idle CPU**:
  - `SpaceMonitor` fast poll: 1 `CGSGetActiveSpace` call every 50ms (~10µs/call, < 0.05% CPU) with timer coalescing (`tolerance: 0.015s`).
  - `MissionControlOverlayController`: Completely stopped when disabled. When enabled and idle, inspects only Dock/WindowManager's 1–2 top-level AX nodes every 200ms and exits immediately on the fast-path.
- **UI Rendering**: HUD panels and `NSHostingView` instances are pooled and reused per display; Mission Control panels diff against `lastPayloadsByKey` and skip redraws when geometry and content are unchanged.

---

## 6. Known Limitations & Future Evolution

### Current Tradeoffs / Limitations
1. **Private API Dependency**: `CGSCopyManagedDisplaySpaces` and `CGSGetActiveSpace` are undocumented SkyLight symbols. While stable for over a decade across macOS releases (used by `yabai`, `Spaceman`, `WhichSpace`, `AltTab`), a future macOS release could alter dictionary keys or restrict access.
2. **Localization in Mission Control AX Matching**: `parseDesktopNumber(from:)` matches `"Desktop N"` / `"Space N"` titles directly and falls back to left-to-right spatial ordering (`sorted { $0.axRectAppKit.minX < $1.axRectAppKit.minX }`) for non-English macOS locales.
3. **Natural Scrolling Direction on Fluid Swipes**: `SpaceSwitchPredictor.handleGesture` assumes default macOS swipe direction; users who invert horizontal swipe direction could see a brief wrong prediction corrected ~350ms later by `SpaceMonitor`.
4. **Testability**: System boundary calls (`CGS*`, `AXUIElement`, `CGEventTap`) are currently called directly inside their service classes rather than behind protocols.

### Recommended Next Steps for Productionization
1. **Protocol-Based System Abstractions**: Extract `SpaceProvider`, `AXTreeProvider`, and `EventTapProvider` protocols so `SpaceMonitor`, `SpaceSwitchPredictor`, and `MissionControlOverlayController` can be covered by deterministic `XCTest` suites (multi-monitor diffs, Space 1 empty UUID, rapid-press chaining, deduplication windows).
2. **Fuzzy Quick Switcher**: Add a Spotlight-style keyboard launcher (`⌘⇧Space`) to jump directly to any desktop by name.
3. **Persistent Corner Badge Mode**: Optional always-on-screen subtle desktop label alongside the transient switch HUD.
4. **Release Pipeline**: Add an `.icns` app icon, Developer ID signing + notarization (`notarytool`), DMG packaging, and Sparkle auto-updates.
