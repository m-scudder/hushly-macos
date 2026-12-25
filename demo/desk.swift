// Makes the throwaway Mac's screen 1280 x 800, so text reads well in a small recording, and sets the wallpaper.
import AppKit
let id = CGMainDisplayID()
let modes = (CGDisplayCopyAllDisplayModes(id, [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary) as? [CGDisplayMode]) ?? []
for m in modes { print(m.width, m.height, "pixels", m.pixelWidth, m.pixelHeight) }
let fit = modes.filter { $0.width == 1280 && $0.height == 800 } + modes.filter { $0.width == 1440 && $0.height == 900 } + modes.filter { $0.width == 1280 }
if let m = fit.first {
    var c: CGDisplayConfigRef?
    CGBeginDisplayConfiguration(&c)
    CGConfigureDisplayWithDisplayMode(c, id, m, nil)
    print("set", m.width, m.height, CGCompleteDisplayConfiguration(c, .permanently).rawValue)
}
sleep(2)
do { try NSWorkspace.shared.setDesktopImageURL(URL(fileURLWithPath: CommandLine.arguments[1]), for: NSScreen.main!, options: [:]) } catch { print(error) }
