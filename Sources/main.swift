import Cocoa
import CoreAudio
import AudioToolbox
import ObjectiveC

// MARK: - Private Frameworks Dynamic Loading

final class PrivateDFR {
    static let shared = PrivateDFR()

    private typealias ShowCloseBoxFn = @convention(c) (ObjCBool) -> Void
    private typealias PresentPlacementFn = @convention(c) (AnyObject, Selector, NSTouchBar, Int64, NSTouchBarItem.Identifier?) -> Void
    private typealias DismissFn = @convention(c) (AnyObject, Selector, NSTouchBar) -> Void

    private let showCloseBox: ShowCloseBoxFn?
    private let presentWithPlacement: PresentPlacementFn?
    private let presentSel = NSSelectorFromString("presentSystemModalTouchBar:placement:systemTrayItemIdentifier:")
    private let dismissFn: DismissFn?
    private let dismissSel = NSSelectorFromString("dismissSystemModalTouchBar:")

    private init() {
        if let handle = dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation", RTLD_LAZY),
           let sym = dlsym(handle, "DFRSystemModalShowsCloseBoxWhenFrontMost") {
            self.showCloseBox = unsafeBitCast(sym, to: ShowCloseBoxFn.self)
        } else {
            self.showCloseBox = nil
        }

        if let meta: AnyClass = object_getClass(NSTouchBar.self) {
            if let m = class_getInstanceMethod(meta, presentSel) {
                self.presentWithPlacement = unsafeBitCast(method_getImplementation(m), to: PresentPlacementFn.self)
            } else {
                self.presentWithPlacement = nil
            }
            if let m = class_getInstanceMethod(meta, dismissSel) {
                self.dismissFn = unsafeBitCast(method_getImplementation(m), to: DismissFn.self)
            } else {
                self.dismissFn = nil
            }
        } else {
            self.presentWithPlacement = nil
            self.dismissFn = nil
        }
    }

    func setShowsCloseBox(_ shows: Bool) {
        showCloseBox?(ObjCBool(shows))
    }

    func presentFullWidth(_ touchBar: NSTouchBar) {
        setShowsCloseBox(false)
        presentWithPlacement?(NSTouchBar.self, presentSel, touchBar, 1, nil)
    }

    func dismiss(_ touchBar: NSTouchBar) {
        dismissFn?(NSTouchBar.self, dismissSel, touchBar)
    }
}

// MARK: - Blank Control Strip (keeps Touch Bar black when enabled, restores original when disabled)

final class BlankControlStrip {
    static let shared = BlankControlStrip()

    private let agentDomain = "com.apple.touchbar.agent" as CFString
    private let stripDomain = "com.apple.controlstrip" as CFString

    private init() {}

    func apply() {
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: "backupSaved") {
            let currentMode = CFPreferencesCopyAppValue("PresentationModeGlobal" as CFString, agentDomain) as? String
            let currentFull = CFPreferencesCopyAppValue("FullCustomized" as CFString, stripDomain) as? [String]
            let currentMini = CFPreferencesCopyAppValue("MiniCustomized" as CFString, stripDomain) as? [String]

            // If Touch Bar is already blanked (e.g. left over from a prior run), don't save the blank state as "original".
            let alreadyBlanked = (currentMode == "fullControlStrip")
                && (currentFull?.isEmpty ?? false)
                && (currentMini?.isEmpty ?? true)

            if !alreadyBlanked {
                if let mode = currentMode {
                    defaults.set(true, forKey: "backupHasPresentationMode")
                    defaults.set(mode, forKey: "backupPresentationModeGlobal")
                } else {
                    defaults.set(false, forKey: "backupHasPresentationMode")
                }

                if let full = currentFull, !full.isEmpty {
                    defaults.set(true, forKey: "backupHasFullCustomized")
                    defaults.set(full, forKey: "backupFullCustomized")
                } else {
                    defaults.set(false, forKey: "backupHasFullCustomized")
                }

                if let mini = currentMini, !mini.isEmpty {
                    defaults.set(true, forKey: "backupHasMiniCustomized")
                    defaults.set(mini, forKey: "backupMiniCustomized")
                } else {
                    defaults.set(false, forKey: "backupHasMiniCustomized")
                }
            } else {
                defaults.set(false, forKey: "backupHasPresentationMode")
                defaults.set(false, forKey: "backupHasFullCustomized")
                defaults.set(false, forKey: "backupHasMiniCustomized")
            }

            defaults.set(true, forKey: "backupSaved")
            defaults.synchronize()
        }

        CFPreferencesSetAppValue("PresentationModeGlobal" as CFString, "fullControlStrip" as CFString, agentDomain)
        CFPreferencesAppSynchronize(agentDomain)

        CFPreferencesSetAppValue("FullCustomized" as CFString, [] as CFArray, stripDomain)
        CFPreferencesSetAppValue("MiniCustomized" as CFString, [] as CFArray, stripDomain)
        CFPreferencesAppSynchronize(stripDomain)

        restartControlStrip()
    }

    func restore() {
        let defaults = UserDefaults.standard

        if defaults.bool(forKey: "backupSaved") {
            if defaults.bool(forKey: "backupHasPresentationMode"),
               let mode = defaults.string(forKey: "backupPresentationModeGlobal") {
                CFPreferencesSetAppValue("PresentationModeGlobal" as CFString, mode as CFString, agentDomain)
            } else {
                CFPreferencesSetAppValue("PresentationModeGlobal" as CFString, nil, agentDomain)
            }

            if defaults.bool(forKey: "backupHasFullCustomized"),
               let full = defaults.stringArray(forKey: "backupFullCustomized"), !full.isEmpty {
                CFPreferencesSetAppValue("FullCustomized" as CFString, full as CFArray, stripDomain)
            } else {
                CFPreferencesSetAppValue("FullCustomized" as CFString, nil, stripDomain)
            }

            if defaults.bool(forKey: "backupHasMiniCustomized"),
               let mini = defaults.stringArray(forKey: "backupMiniCustomized"), !mini.isEmpty {
                CFPreferencesSetAppValue("MiniCustomized" as CFString, mini as CFArray, stripDomain)
            } else {
                CFPreferencesSetAppValue("MiniCustomized" as CFString, nil, stripDomain)
            }

            defaults.removeObject(forKey: "backupSaved")
            defaults.removeObject(forKey: "backupHasPresentationMode")
            defaults.removeObject(forKey: "backupPresentationModeGlobal")
            defaults.removeObject(forKey: "backupHasFullCustomized")
            defaults.removeObject(forKey: "backupFullCustomized")
            defaults.removeObject(forKey: "backupHasMiniCustomized")
            defaults.removeObject(forKey: "backupMiniCustomized")
            defaults.synchronize()
        } else {
            // Fallback: clear blank overrides back to macOS defaults
            CFPreferencesSetAppValue("PresentationModeGlobal" as CFString, nil, agentDomain)
            CFPreferencesSetAppValue("FullCustomized" as CFString, nil, stripDomain)
            CFPreferencesSetAppValue("MiniCustomized" as CFString, nil, stripDomain)
        }

        CFPreferencesAppSynchronize(agentDomain)
        CFPreferencesAppSynchronize(stripDomain)
        restartControlStrip()
    }

    private func restartControlStrip() {
        let task = Process()
        task.launchPath = "/usr/bin/killall"
        task.arguments = ["ControlStrip"]
        try? task.run()
        task.waitUntilExit()
    }
}

// MARK: - Brightness Controller (DisplayServices)

final class BrightnessController {
    static let shared = BrightnessController()

    private typealias GetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightnessFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias SetBrightnessWithTypeFn = @convention(c) (CGDirectDisplayID, Float, Int32) -> Int32
    private typealias CommitSettingsFn = @convention(c) (CGDirectDisplayID) -> Int32
    private typealias IsALSEnabledFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Bool>) -> Int32
    private typealias SetALSEnabledFn = @convention(c) (CGDirectDisplayID, Bool) -> Int32

    private let getFn: GetBrightnessFn?
    private let setFn: SetBrightnessFn?
    private let setWithTypeFn: SetBrightnessWithTypeFn?
    private let commitFn: CommitSettingsFn?
    private let isALSFn: IsALSEnabledFn?
    private let setALSFn: SetALSEnabledFn?

    private var alsPausedForDrag = false
    private var alsRestoreWorkItem: DispatchWorkItem?
    private var lastAppliedTime: CFAbsoluteTime = 0
    private var lastAppliedValue: Float = -1
    private var pendingValue: Float?
    private var isDragging = false

    private init() {
        if let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY) {
            getFn = dlsym(handle, "DisplayServicesGetBrightness").map { unsafeBitCast($0, to: GetBrightnessFn.self) }
            setFn = dlsym(handle, "DisplayServicesSetBrightness").map { unsafeBitCast($0, to: SetBrightnessFn.self) }
            setWithTypeFn = dlsym(handle, "DisplayServicesSetBrightnessWithType").map { unsafeBitCast($0, to: SetBrightnessWithTypeFn.self) }
            commitFn = dlsym(handle, "DisplayServicesCommitSettings").map { unsafeBitCast($0, to: CommitSettingsFn.self) }
            isALSFn = dlsym(handle, "DisplayServicesAmbientLightCompensationEnabled").map { unsafeBitCast($0, to: IsALSEnabledFn.self) }
            setALSFn = dlsym(handle, "DisplayServicesEnableAmbientLightCompensation").map { unsafeBitCast($0, to: SetALSEnabledFn.self) }
        } else {
            getFn = nil
            setFn = nil
            setWithTypeFn = nil
            commitFn = nil
            isALSFn = nil
            setALSFn = nil
        }
    }

    private func targetDisplayID() -> CGDirectDisplayID {
        var displayCount: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &displayCount)
        if displayCount > 0 {
            var displays = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
            CGGetActiveDisplayList(displayCount, &displays, &displayCount)
            if let builtin = displays.first(where: { CGDisplayIsBuiltin($0) != 0 }) {
                return builtin
            }
        }
        return CGMainDisplayID()
    }

    func getBrightness() -> Float {
        var value: Float = 0.5
        if let getFn = getFn, getFn(targetDisplayID(), &value) == 0 {
            return max(0.0, min(1.0, value))
        }
        return value
    }

    private func applyImmediate(_ value: Float) {
        let clamped = max(0.0, min(1.0, value))
        let did = targetDisplayID()
        if let setWithTypeFn = setWithTypeFn {
            _ = setWithTypeFn(did, clamped, 1) // type 1 = interactive User Slider
        } else {
            _ = setFn?(did, clamped)
        }
        lastAppliedTime = CFAbsoluteTimeGetCurrent()
        lastAppliedValue = clamped
        pendingValue = nil
    }

    func beginDrag() {
        isDragging = true
        alsRestoreWorkItem?.cancel()
        alsRestoreWorkItem = nil

        if !alsPausedForDrag {
            let did = targetDisplayID()
            var enabled = false
            if let isALSFn = isALSFn, isALSFn(did, &enabled) == 0, enabled {
                _ = setALSFn?(did, false)
                alsPausedForDrag = true
            }
        }
    }

    func setBrightness(_ value: Float) {
        let clamped = max(0.0, min(1.0, value))
        pendingValue = clamped

        let now = CFAbsoluteTimeGetCurrent()
        // Coalesce rapid touch events (~50Hz max) to prevent DisplayServices XPC backlog
        if now - lastAppliedTime >= 0.020 || abs(clamped - lastAppliedValue) >= 0.03 {
            applyImmediate(clamped)
        }
    }

    func endDrag() {
        guard isDragging else { return }
        isDragging = false

        if let finalVal = pendingValue {
            applyImmediate(finalVal)
        }
        let did = targetDisplayID()
        _ = commitFn?(did)

        if alsPausedForDrag {
            alsRestoreWorkItem?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.restoreAutoBrightnessIfNeeded()
            }
            alsRestoreWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
        }
    }

    func restoreAutoBrightnessIfNeeded() {
        alsRestoreWorkItem?.cancel()
        alsRestoreWorkItem = nil
        if alsPausedForDrag {
            _ = setALSFn?(targetDisplayID(), true)
            alsPausedForDrag = false
        }
    }
}

// MARK: - Volume Controller (CoreAudio)

final class VolumeController {
    static let shared = VolumeController()

    private func defaultOutputDevice() -> AudioDeviceID? {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        return status == noErr && deviceID != kAudioObjectUnknown ? deviceID : nil
    }

    func isMuted() -> Bool {
        guard let deviceID = defaultOutputDevice() else { return false }
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &address) {
            let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &muted)
            if status == noErr {
                return muted != 0
            }
        }
        return false
    }

    func setMuted(_ muted: Bool) {
        guard let deviceID = defaultOutputDevice() else { return }
        var val: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var settable = DarwinBoolean(false)
        if AudioObjectHasProperty(deviceID, &address),
           AudioObjectIsPropertySettable(deviceID, &address, &settable) == noErr,
           settable.boolValue {
            AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &val)
        }
    }

    func getVolume() -> Float {
        guard let deviceID = defaultOutputDevice() else { return 0.5 }
        var volume: Float32 = 0.5
        var size = UInt32(MemoryLayout<Float32>.size)

        var virtualAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &virtualAddr) {
            let status = AudioObjectGetPropertyData(deviceID, &virtualAddr, 0, nil, &size, &volume)
            if status == noErr {
                return max(0.0, min(1.0, volume))
            }
        }

        for ch: UInt32 in [0, 1] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: ch
            )
            if AudioObjectHasProperty(deviceID, &addr) {
                let status = AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &volume)
                if status == noErr {
                    return max(0.0, min(1.0, volume))
                }
            }
        }
        return volume
    }

    func setVolume(_ value: Float) {
        guard let deviceID = defaultOutputDevice() else { return }
        var clamped: Float32 = max(0.0, min(1.0, value))
        let size = UInt32(MemoryLayout<Float32>.size)

        if clamped > 0.005 && isMuted() {
            setMuted(false)
        } else if clamped <= 0.001 {
            setMuted(true)
        }

        var virtualAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var settable = DarwinBoolean(false)
        if AudioObjectHasProperty(deviceID, &virtualAddr),
           AudioObjectIsPropertySettable(deviceID, &virtualAddr, &settable) == noErr,
           settable.boolValue {
            AudioObjectSetPropertyData(deviceID, &virtualAddr, 0, nil, size, &clamped)
            return
        }

        for ch: UInt32 in [0, 1, 2] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: ch
            )
            var chSettable = DarwinBoolean(false)
            if AudioObjectHasProperty(deviceID, &addr),
               AudioObjectIsPropertySettable(deviceID, &addr, &chSettable) == noErr,
               chSettable.boolValue {
                AudioObjectSetPropertyData(deviceID, &addr, 0, nil, size, &clamped)
            }
        }
    }
}

// MARK: - Transparent container for rounded HUD (avoids white square under corners)

final class ClearView: NSView {
    override var isOpaque: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill()
    }
}

// MARK: - On-Screen Minimal HUD (Only on main display, never Touch Bar)

final class SliderHUD {
    enum Kind {
        case brightness
        case volume
    }

    private let panel: NSPanel
    private let iconView: NSImageView
    private let barBackground: NSView
    private let barFill: NSView
    private let percentLabel: NSTextField
    private var barFillWidthConstraint: NSLayoutConstraint!
    private var hideWorkItem: DispatchWorkItem?
    private let maxBarWidth: CGFloat = 156

    init() {
        let size = NSSize(width: 260, height: 48)
        panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.appearance = NSAppearance(named: .vibrantDark)

        let container = ClearView(frame: NSRect(origin: .zero, size: size))
        container.layer?.cornerRadius = 14
        container.layer?.masksToBounds = true
        if #available(macOS 10.15, *) {
            container.layer?.cornerCurve = .continuous
        }

        let visualEffect = NSVisualEffectView(frame: container.bounds)
        visualEffect.autoresizingMask = [.width, .height]
        visualEffect.material = .hudWindow
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = 14
        visualEffect.layer?.masksToBounds = true
        if #available(macOS 10.15, *) {
            visualEffect.layer?.cornerCurve = .continuous
        }

        iconView = NSImageView()
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.contentTintColor = .labelColor

        barBackground = NSView()
        barBackground.translatesAutoresizingMaskIntoConstraints = false
        barBackground.wantsLayer = true
        barBackground.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.18).cgColor
        barBackground.layer?.cornerRadius = 3

        barFill = NSView()
        barFill.translatesAutoresizingMaskIntoConstraints = false
        barFill.wantsLayer = true
        barFill.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.9).cgColor
        barFill.layer?.cornerRadius = 3

        percentLabel = NSTextField(labelWithString: "0%")
        percentLabel.translatesAutoresizingMaskIntoConstraints = false
        percentLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        percentLabel.textColor = .labelColor
        percentLabel.alignment = .right

        barBackground.addSubview(barFill)
        visualEffect.addSubview(iconView)
        visualEffect.addSubview(barBackground)
        visualEffect.addSubview(percentLabel)
        container.addSubview(visualEffect)

        barFillWidthConstraint = barFill.widthAnchor.constraint(equalToConstant: 0)

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor, constant: 16),
            iconView.centerYAnchor.constraint(equalTo: visualEffect.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 20),
            iconView.heightAnchor.constraint(equalToConstant: 20),

            barBackground.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 12),
            barBackground.centerYAnchor.constraint(equalTo: visualEffect.centerYAnchor),
            barBackground.widthAnchor.constraint(equalToConstant: maxBarWidth),
            barBackground.heightAnchor.constraint(equalToConstant: 6),

            barFill.leadingAnchor.constraint(equalTo: barBackground.leadingAnchor),
            barFill.topAnchor.constraint(equalTo: barBackground.topAnchor),
            barFill.bottomAnchor.constraint(equalTo: barBackground.bottomAnchor),
            barFillWidthConstraint,

            percentLabel.leadingAnchor.constraint(equalTo: barBackground.trailingAnchor, constant: 10),
            percentLabel.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor, constant: -14),
            percentLabel.centerYAnchor.constraint(equalTo: visualEffect.centerYAnchor),
        ])

        panel.contentView = container
        panel.invalidateShadow()
    }

    func show(kind: Kind, value: Float) {
        let clamped = max(0.0, min(1.0, value))
        let pct = Int(round(clamped * 100))

        let symbolName: String
        switch kind {
        case .brightness:
            symbolName = clamped < 0.35 ? "sun.min.fill" : "sun.max.fill"
        case .volume:
            if pct == 0 {
                symbolName = "speaker.slash.fill"
            } else if pct < 35 {
                symbolName = "speaker.wave.1.fill"
            } else if pct < 70 {
                symbolName = "speaker.wave.2.fill"
            } else {
                symbolName = "speaker.wave.3.fill"
            }
        }

        if let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) {
            let config = NSImage.SymbolConfiguration(pointSize: 16, weight: .medium)
            iconView.image = img.withSymbolConfiguration(config)
        }

        barFillWidthConstraint.constant = maxBarWidth * CGFloat(clamped)
        percentLabel.stringValue = "\(pct)%"

        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let frame = screen.visibleFrame
            let x = frame.midX - panel.frame.width / 2
            let y = frame.minY + 68
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }

        hideWorkItem?.cancel()
        panel.alphaValue = 1.0
        panel.orderFrontRegardless()
        panel.invalidateShadow()

        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.25
                self.panel.animator().alphaValue = 0.0
            }, completionHandler: {
                if self.panel.alphaValue < 0.05 {
                    self.panel.orderOut(nil)
                }
            })
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }
}

// MARK: - Settings

enum Sensitivity: Double {
    case low = 0.65
    case medium = 1.0
    case high = 1.5
}

final class Settings {
    static let shared = Settings()
    private let defaults = UserDefaults.standard

    var requiredFingers: Int {
        get {
            let v = defaults.integer(forKey: "requiredFingers")
            return v == 2 ? 2 : 1
        }
        set { defaults.set(newValue, forKey: "requiredFingers") }
    }

    var sensitivity: Sensitivity {
        get {
            let raw = defaults.double(forKey: "sensitivity")
            return Sensitivity(rawValue: raw) ?? .medium
        }
        set { defaults.set(newValue.rawValue, forKey: "sensitivity") }
    }

    var showHUD: Bool {
        get {
            if defaults.object(forKey: "showHUD") == nil { return true }
            return defaults.bool(forKey: "showHUD")
        }
        set { defaults.set(newValue, forKey: "showHUD") }
    }
}

// MARK: - Pure Black Touch Bar Interactive View

final class BlackBarTouchView: NSView {
    private enum Zone {
        case none
        case brightness
        case volume
    }

    var onAdjust: ((SliderHUD.Kind, Float) -> Void)?

    private var activeZone: Zone = .none
    private var initialX: CGFloat = 0
    private var effectiveStartX: CGFloat = 0
    private var initialValue: Float = 0
    private var isDragging = false

    private let activationThreshold: CGFloat = 12.0

    override var intrinsicContentSize: NSSize {
        return NSSize(width: 1085, height: 30)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        allowedTouchTypes = [.direct]
        wantsRestingTouches = false
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        dirtyRect.fill()
    }

    private func averageX(for touches: Set<NSTouch>) -> CGFloat {
        guard !touches.isEmpty else { return 0 }
        let sum = touches.reduce(CGFloat(0)) { $0 + $1.location(in: self).x }
        return sum / CGFloat(touches.count)
    }

    private func resetTracking() {
        if activeZone == .brightness && isDragging {
            BrightnessController.shared.endDrag()
        }
        activeZone = .none
        isDragging = false
    }

    override func touchesBegan(with event: NSEvent) {
        let touching = event.touches(matching: .touching, in: self)
        let needed = Settings.shared.requiredFingers
        guard touching.count == needed, bounds.width > 1 else {
            resetTracking()
            return
        }

        if activeZone == .brightness && isDragging {
            BrightnessController.shared.endDrag()
        }

        let x = averageX(for: touching)
        let ratio = x / bounds.width

        if ratio < 0.45 {
            activeZone = .brightness
            initialValue = BrightnessController.shared.getBrightness()
        } else if ratio > 0.55 {
            activeZone = .volume
            initialValue = VolumeController.shared.getVolume()
        } else {
            activeZone = .none
        }

        initialX = x
        effectiveStartX = x
        isDragging = false
    }

    override func touchesMoved(with event: NSEvent) {
        guard activeZone != .none else { return }
        let touching = event.touches(matching: .touching, in: self)
        let needed = Settings.shared.requiredFingers
        guard touching.count == needed, bounds.width > 1 else {
            resetTracking()
            return
        }

        let x = averageX(for: touching)

        if !isDragging {
            if abs(x - initialX) < activationThreshold {
                return
            }
            isDragging = true
            effectiveStartX = x
            switch activeZone {
            case .brightness:
                BrightnessController.shared.beginDrag()
                initialValue = BrightnessController.shared.getBrightness()
            case .volume:
                initialValue = VolumeController.shared.getVolume()
            case .none:
                return
            }
        }

        let deltaX = x - effectiveStartX
        let span = max(120.0, (bounds.width * 0.36) / CGFloat(Settings.shared.sensitivity.rawValue))
        let newValue = max(0.0, min(1.0, initialValue + Float(deltaX / span)))

        switch activeZone {
        case .brightness:
            BrightnessController.shared.setBrightness(newValue)
            onAdjust?(.brightness, newValue)
        case .volume:
            VolumeController.shared.setVolume(newValue)
            onAdjust?(.volume, newValue)
        case .none:
            break
        }
    }

    override func touchesEnded(with event: NSEvent) {
        let remaining = event.touches(matching: .touching, in: self)
        if remaining.count < Settings.shared.requiredFingers {
            resetTracking()
        }
    }

    override func touchesCancelled(with event: NSEvent) {
        resetTracking()
    }
}

// MARK: - App Delegate

final class AppDelegate: NSObject, NSApplicationDelegate, NSTouchBarDelegate {
    private let itemIdentifier = NSTouchBarItem.Identifier("com.yxonic.blackbar.surface")
    private var touchBar: NSTouchBar!
    private var sliderView: BlackBarTouchView!
    private let hud = SliderHUD()

    private var statusItem: NSStatusItem!
    private var enabled = true

    private let launchAgentURL: URL = {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/com.yxonic.blackbar.plist")
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupTouchBar()
        setupMenuBar()
        setupObservers()
        enableSliding()
    }

    private func setupTouchBar() {
        sliderView = BlackBarTouchView(frame: NSRect(x: 0, y: 0, width: 1085, height: 30))
        sliderView.onAdjust = { [weak self] kind, value in
            guard let self = self, Settings.shared.showHUD else { return }
            self.hud.show(kind: kind, value: value)
        }

        touchBar = NSTouchBar()
        touchBar.delegate = self
        touchBar.defaultItemIdentifiers = [itemIdentifier]
    }

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        guard identifier == itemIdentifier else { return nil }
        let item = NSCustomTouchBarItem(identifier: identifier)
        item.view = sliderView
        return item
    }

    private func enableSliding() {
        enabled = true
        BlankControlStrip.shared.apply()
        PrivateDFR.shared.presentFullWidth(touchBar)
        // Re-present briefly after ControlStrip respawns so modal bar stays on top
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self = self, self.enabled else { return }
            PrivateDFR.shared.presentFullWidth(self.touchBar)
        }
    }

    private func disableSliding() {
        enabled = false
        PrivateDFR.shared.dismiss(touchBar)
        BlankControlStrip.shared.restore()
    }

    private func setupObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        let wakeNotifications: [Notification.Name] = [
            NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification
        ]
        for name in wakeNotifications {
            wsCenter.addObserver(self, selector: #selector(handleWakeReassert), name: name, object: nil)
        }
        wsCenter.addObserver(
            self,
            selector: #selector(handleAppActivated),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
    }

    @objc private func handleWakeReassert() {
        guard enabled else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self = self, self.enabled else { return }
            BlankControlStrip.shared.apply()
            PrivateDFR.shared.presentFullWidth(self.touchBar)
        }
    }

    @objc private func handleAppActivated() {
        guard enabled else { return }
        PrivateDFR.shared.presentFullWidth(touchBar)
    }

    // MARK: Menu Bar UI

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            if let img = NSImage(systemSymbolName: "slider.horizontal.below.rectangle", accessibilityDescription: "BlackBar") {
                img.isTemplate = true
                button.image = img
            } else {
                button.title = "BB"
            }
        }
        rebuildMenu()
    }

    private func rebuildMenu() {
        let menu = NSMenu()

        let statusTitle = enabled
            ? "BlackBar: On (left brightness / right volume)"
            : "BlackBar: Off (original Touch Bar)"
        let header = NSMenuItem(title: statusTitle, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        menu.addItem(NSMenuItem.separator())

        let toggleItem = NSMenuItem(
            title: enabled ? "Turn Off BlackBar" : "Turn On BlackBar",
            action: #selector(toggleEnabled),
            keyEquivalent: ""
        )
        toggleItem.target = self
        menu.addItem(toggleItem)

        menu.addItem(NSMenuItem.separator())

        let oneFinger = NSMenuItem(title: "One-finger swipe", action: #selector(setOneFinger), keyEquivalent: "")
        oneFinger.target = self
        oneFinger.state = Settings.shared.requiredFingers == 1 ? .on : .off
        menu.addItem(oneFinger)

        let twoFinger = NSMenuItem(title: "Two-finger swipe", action: #selector(setTwoFinger), keyEquivalent: "")
        twoFinger.target = self
        twoFinger.state = Settings.shared.requiredFingers == 2 ? .on : .off
        menu.addItem(twoFinger)

        menu.addItem(NSMenuItem.separator())

        let sensItem = NSMenuItem(title: "Sensitivity", action: nil, keyEquivalent: "")
        let sensMenu = NSMenu()
        for (title, val) in [("Low", Sensitivity.low), ("Medium", Sensitivity.medium), ("High", Sensitivity.high)] {
            let item = NSMenuItem(title: title, action: #selector(selectSensitivity(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = val.rawValue
            item.state = Settings.shared.sensitivity == val ? .on : .off
            sensMenu.addItem(item)
        }
        sensItem.submenu = sensMenu
        menu.addItem(sensItem)

        let hudItem = NSMenuItem(title: "Show on-screen HUD", action: #selector(toggleHUD), keyEquivalent: "")
        hudItem.target = self
        hudItem.state = Settings.shared.showHUD ? .on : .off
        menu.addItem(hudItem)

        let autoStartItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        autoStartItem.target = self
        autoStartItem.state = FileManager.default.fileExists(atPath: launchAgentURL.path) ? .on : .off
        menu.addItem(autoStartItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(title: "Quit BlackBar", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    @objc private func toggleEnabled() {
        if enabled {
            disableSliding()
        } else {
            enableSliding()
        }
        rebuildMenu()
    }

    @objc private func setOneFinger() {
        Settings.shared.requiredFingers = 1
        rebuildMenu()
    }

    @objc private func setTwoFinger() {
        Settings.shared.requiredFingers = 2
        rebuildMenu()
    }

    @objc private func selectSensitivity(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? Double, let s = Sensitivity(rawValue: raw) {
            Settings.shared.sensitivity = s
        }
        rebuildMenu()
    }

    @objc private func toggleHUD() {
        Settings.shared.showHUD.toggle()
        rebuildMenu()
    }

    @objc private func toggleLaunchAtLogin() {
        if FileManager.default.fileExists(atPath: launchAgentURL.path) {
            try? FileManager.default.removeItem(at: launchAgentURL)
        } else {
            let dir = launchAgentURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let appExec = Bundle.main.executablePath
                ?? "\(NSHomeDirectory())/Applications/BlackBar.app/Contents/MacOS/BlackBar"
            let plist: [String: Any] = [
                "Label": "com.yxonic.blackbar",
                "ProgramArguments": [appExec],
                "RunAtLoad": true,
                "KeepAlive": false
            ]
            if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
                try? data.write(to: launchAgentURL)
            }
        }
        rebuildMenu()
    }

    func applicationWillTerminate(_ notification: Notification) {
        BrightnessController.shared.restoreAutoBrightnessIfNeeded()
        if enabled {
            PrivateDFR.shared.dismiss(touchBar)
            BlankControlStrip.shared.restore()
        }
    }

    @objc private func quitApp() {
        BrightnessController.shared.restoreAutoBrightnessIfNeeded()
        if enabled {
            PrivateDFR.shared.dismiss(touchBar)
            BlankControlStrip.shared.restore()
        }
        NSApp.terminate(nil)
    }
}

// MARK: - Entry Point

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
