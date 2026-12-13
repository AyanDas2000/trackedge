// System levels: output volume (CoreAudio), built-in display brightness
// (DisplayServices), external display brightness and volume (DDC/CI),
// and keyboard backlight (CoreBrightness). All levels are 0...1.

import AppKit
import AudioToolbox
import CoreAudio
import CoreGraphics

// MARK: - Volume

enum AudioRoute {
    case speakers, headphones, airpods, bluetooth, display, airplay, usb, other

    var symbol: String {
        switch self {
        case .speakers: return "speaker.wave.2.fill"
        case .headphones: return "headphones"
        case .airpods: return "airpods"
        case .bluetooth: return "hifispeaker.fill"
        case .display: return "display"
        case .airplay: return "airplayaudio"
        case .usb: return "hifispeaker.fill"
        case .other: return "speaker.wave.2.fill"
        }
    }
}

enum Volume {
    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                                _ element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain)
        -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    static var device: AudioDeviceID {
        var addr = address(kAudioHardwarePropertyDefaultOutputDevice)
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return id
    }

    private static func getFloat(_ dev: AudioDeviceID, _ selector: AudioObjectPropertySelector,
                                 element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> Float? {
        var addr = address(selector, kAudioDevicePropertyScopeOutput, element)
        guard AudioObjectHasProperty(dev, &addr) else { return nil }
        var v = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &v) == noErr ? v : nil
    }

    @discardableResult
    private static func setFloat(_ dev: AudioDeviceID, _ selector: AudioObjectPropertySelector, _ value: Float,
                                 element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> Bool {
        var addr = address(selector, kAudioDevicePropertyScopeOutput, element)
        guard AudioObjectHasProperty(dev, &addr) else { return false }
        var settable: DarwinBoolean = false
        AudioObjectIsPropertySettable(dev, &addr, &settable)
        guard settable.boolValue else { return false }
        var v = Float32(value)
        return AudioObjectSetPropertyData(dev, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &v) == noErr
    }

    /// nil when the output has no adjustable volume (many HDMI/DP outputs).
    static var level: Float? {
        let dev = device
        if let v = getFloat(dev, kAudioHardwareServiceDeviceProperty_VirtualMainVolume) { return v }
        if let v = getFloat(dev, kAudioDevicePropertyVolumeScalar) { return v }
        let channels = [1, 2].compactMap { getFloat(dev, kAudioDevicePropertyVolumeScalar, element: UInt32($0)) }
        return channels.isEmpty ? nil : channels.reduce(0, +) / Float(channels.count)
    }

    @discardableResult
    static func set(_ value: Float) -> Bool {
        let dev = device
        let v = min(max(value, 0), 1)
        var ok = setFloat(dev, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, v)
        if !ok { ok = setFloat(dev, kAudioDevicePropertyVolumeScalar, v) }
        if !ok {
            ok = [1, 2].map { setFloat(dev, kAudioDevicePropertyVolumeScalar, v, element: UInt32($0)) }.contains(true)
        }
        if ok && v > 0 && isMuted { isMuted = false }
        return ok
    }

    static var isMuted: Bool {
        get {
            var addr = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
            var m = UInt32(0)
            var size = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectHasProperty(device, &addr),
                  AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &m) == noErr else { return false }
            return m != 0
        }
        set {
            var addr = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
            var m = UInt32(newValue ? 1 : 0)
            guard AudioObjectHasProperty(device, &addr) else { return }
            AudioObjectSetPropertyData(device, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &m)
        }
    }

    static var deviceName: String {
        var addr = address(kAudioObjectPropertyName)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &name) == noErr, let name else { return "Output" }
        return name.takeRetainedValue() as String
    }

    static var route: AudioRoute {
        let dev = device
        var addr = address(kAudioDevicePropertyTransportType)
        var transport = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &transport)
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn:
            var src = UInt32(0)
            var dsAddr = address(kAudioDevicePropertyDataSource, kAudioDevicePropertyScopeOutput)
            if AudioObjectHasProperty(dev, &dsAddr),
               AudioObjectGetPropertyData(dev, &dsAddr, 0, nil, &size, &src) == noErr,
               src == 0x6864_706E /* 'hdpn' */ {
                return .headphones
            }
            return .speakers
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            let n = deviceName.lowercased()
            if n.contains("airpods") { return .airpods }
            if n.contains("head") || n.contains("buds") || n.contains("bose") || n.contains("sony") { return .headphones }
            return .bluetooth
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort:
            return .display
        case kAudioDeviceTransportTypeAirPlay:
            return .airplay
        case kAudioDeviceTransportTypeUSB:
            return .usb
        default:
            return .other
        }
    }
}

// MARK: - Built-in display brightness

enum BuiltInBrightness {
    private static let handle = dlopen(
        "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private static let getFn: (@convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32)? = {
        guard let handle, let s = dlsym(handle, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(s, to: (@convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32).self)
    }()
    private static let setFn: (@convention(c) (UInt32, Float) -> Int32)? = {
        guard let handle, let s = dlsym(handle, "DisplayServicesSetBrightness") else { return nil }
        return unsafeBitCast(s, to: (@convention(c) (UInt32, Float) -> Int32).self)
    }()

    static func get(_ display: CGDirectDisplayID) -> Float? {
        var v: Float = 0
        guard let getFn, getFn(display, &v) == 0 else { return nil }
        return v
    }

    @discardableResult
    static func set(_ display: CGDirectDisplayID, _ value: Float) -> Bool {
        guard let setFn else { return false }
        return setFn(display, min(max(value, 0), 1)) == 0
    }
}

// MARK: - Keyboard backlight

enum KeyboardBacklight {
    private static let client: NSObject? = {
        guard Bundle(path: "/System/Library/PrivateFrameworks/CoreBrightness.framework")?.load() == true,
              let cls = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else { return nil }
        return cls.init()
    }()

    private static let keyboardID: UInt64? = {
        guard let client else { return nil }
        let sel = NSSelectorFromString("copyKeyboardBacklightIDs")
        guard client.responds(to: sel),
              let ids = client.perform(sel)?.takeRetainedValue() as? [NSNumber],
              let first = ids.first else { return nil }
        return first.uint64Value
    }()

    static var available: Bool { keyboardID != nil }

    static var level: Float? {
        guard let client, let id = keyboardID else { return nil }
        let sel = NSSelectorFromString("brightnessForKeyboard:")
        guard client.responds(to: sel) else { return nil }
        typealias Fn = @convention(c) (AnyObject, Selector, UInt64) -> Float
        return unsafeBitCast(client.method(for: sel), to: Fn.self)(client, sel, id)
    }

    @discardableResult
    static func set(_ value: Float) -> Bool {
        guard let client, let id = keyboardID else { return false }
        let v = min(max(value, 0), 1)
        let sel = NSSelectorFromString("setBrightness:forKeyboard:")
        guard client.responds(to: sel) else { return false }
        typealias Fn = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool
        return unsafeBitCast(client.method(for: sel), to: Fn.self)(client, sel, v, id)
    }
}

// MARK: - Displays

enum Displays {
    static func id(of screen: NSScreen) -> CGDirectDisplayID {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? CGMainDisplayID()
    }

    /// The screen the pointer is on.
    static var screenUnderCursor: NSScreen {
        let p = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    static func screen(for id: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first { Self.id(of: $0) == id }
    }

    static func name(_ id: CGDirectDisplayID) -> String {
        screen(for: id)?.localizedName ?? (CGDisplayIsBuiltin(id) != 0 ? "Built-in Display" : "Display")
    }

    static func brightness(_ id: CGDirectDisplayID) -> Float? {
        CGDisplayIsBuiltin(id) != 0 ? BuiltInBrightness.get(id) : DDC.shared.cachedOrRead(id, .brightness)
    }

    static func setBrightness(_ id: CGDirectDisplayID, _ v: Float) -> Bool {
        if CGDisplayIsBuiltin(id) != 0 { return BuiltInBrightness.set(id, v) }
        return DDC.shared.set(id, .brightness, v)
    }
}
