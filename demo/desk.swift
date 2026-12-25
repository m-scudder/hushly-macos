// Sets the wallpaper of the throwaway Mac.
import AppKit
do { try NSWorkspace.shared.setDesktopImageURL(URL(fileURLWithPath: CommandLine.arguments[1]), for: NSScreen.main!, options: [:]) } catch { print(error) }
