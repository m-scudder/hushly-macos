// A pretend slide deck for the Hushly recording. Everything on it is made up.
import SwiftUI

struct Slide { let title: String; let sub: String; let bars: [CGFloat]; let ground: Color; let ink: Color }
let deck = [
    Slide(title: "Spring menu", sub: "What we learned from 12 weeks of tasting", bars: [], ground: Color(red: 1, green: 0.79, blue: 0.16), ink: Color(red: 0.11, green: 0.14, blue: 0.25)),
    Slide(title: "Lunch grew fastest", sub: "Orders by week", bars: [0.32, 0.4, 0.38, 0.52, 0.6, 0.71, 0.86, 1], ground: Color(red: 1, green: 0.95, blue: 0.82), ink: Color(red: 0.11, green: 0.14, blue: 0.25)),
]

struct Deck: View {
    @State private var n = 0
    let tick = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    var body: some View {
        let s = deck[n]
        VStack(alignment: .leading, spacing: 14) {
            if s.bars.isEmpty { Spacer() }
            Text(s.title).font(.system(size: s.bars.isEmpty ? 88 : 54, weight: .heavy))
            Text(s.sub).font(.system(size: 24, weight: .medium)).opacity(0.75)
            if !s.bars.isEmpty {
                HStack(alignment: .bottom, spacing: 18) {
                    ForEach(s.bars.indices, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 9)
                            .fill(i == s.bars.count - 1 ? Color(red: 0.94, green: 0.32, blue: 0.24) : s.ink.opacity(0.82))
                            .frame(maxWidth: .infinity).frame(height: 380 * s.bars[i])
                    }
                }.frame(height: 390, alignment: .bottom).padding(.top, 14)
            }
            Spacer()
        }
        .foregroundStyle(s.ink)
        .padding(.horizontal, 56).padding(.vertical, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(s.ground)
        .onReceive(tick) { _ in
            let want = FileManager.default.fileExists(atPath: "/tmp/hushly-demo-next") ? 1 : 0
            if want != n { withAnimation(.easeInOut(duration: 0.35)) { n = want } }
        }
    }
}

@main
struct Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let v = NSScreen.main!.visibleFrame
        // Everything sits in the top right 1200 x 750 points, which is the part the clip keeps.
        let r = NSRect(x: v.maxX - 1160, y: v.maxY - 16 - 664, width: 1120, height: 664)
        let w = NSWindow(contentRect: r, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        w.title = "Spring menu"
        w.contentView = NSHostingView(rootView: Deck())
        w.setFrame(r, display: true)
        w.makeKeyAndOrderFront(nil)
        app.run()
    }
}
