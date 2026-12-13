// Which apps are playing sound right now, from Core Audio's process list
// (macOS 14.2+, no permission needed). Helpers count for their app:
// com.brave.Browser.helper -> com.brave.Browser; WebKit's GPU process -> Safari.

import AppKit
import CoreAudio

enum AudioActivity {
    private static func get<T>(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector, _ value: inout T) -> Bool {
        var addr = AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(obj, &addr, 0, nil, &size, &value) == noErr
    }

    /// Bundle ids of processes sending sound out now.
    static func playingBundles() -> [String] {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else { return [] }
        var out: [String] = []
        for id in ids {
            var running: UInt32 = 0
            guard get(id, kAudioProcessPropertyIsRunningOutput, &running), running != 0 else { continue }
            var bundle: Unmanaged<CFString>?
            if get(id, kAudioProcessPropertyBundleID, &bundle), let b = bundle?.takeRetainedValue() as String?, !b.isEmpty {
                out.append(b)
            } else {
                var pid: pid_t = 0
                if get(id, kAudioProcessPropertyPID, &pid), let b = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier {
                    out.append(b)
                }
            }
        }
        return out
    }

    /// True when this app (or one of its helpers) is playing sound.
    static func isPlaying(_ bundle: String, in playing: [String]) -> Bool {
        playing.contains { p in
            p == bundle || p.hasPrefix(bundle + ".")
                || (bundle == BrowserTabs.safari && p.hasPrefix("com.apple.WebKit"))
        }
    }
}
