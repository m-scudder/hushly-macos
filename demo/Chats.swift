// A pretend chat window for the Hushly recording. Every name and message is made up.
import SwiftUI

struct Msg: Identifiable { let id: Int; let me: Bool; let text: String }
let talk = [
    Msg(id: 0, me: false, text: "Is Dev still in the dark?"),
    Msg(id: 1, me: true, text: "Completely. He thinks it's a quiet Friday"),
    Msg(id: 2, me: false, text: "Cake is ordered. 24 people said yes"),
    Msg(id: 3, me: true, text: "Hide the balloons in your car"),
    Msg(id: 4, me: false, text: "DO NOT let him see this chat"),
]

struct Chat: View {
    @State private var shown = 3
    let tick = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("T").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 34, height: 34).background(Color(red: 0.96, green: 0.42, blue: 0.30), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text("Dev's surprise party").font(.system(size: 14, weight: .semibold))
                    Text("Tara, Kabir and you").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
            }.padding(12)
            Divider()
            VStack(spacing: 8) {
                Spacer(minLength: 0)
                ForEach(talk.prefix(shown)) { m in
                    HStack {
                        if m.me { Spacer(minLength: 46) }
                        Text(m.text).font(.system(size: 14)).padding(.horizontal, 12).padding(.vertical, 8)
                            .foregroundStyle(m.me ? .white : .primary)
                            .background(m.me ? Color(red: 0.35, green: 0.28, blue: 0.81) : Color.gray.opacity(0.18),
                                        in: RoundedRectangle(cornerRadius: 15))
                        if !m.me { Spacer(minLength: 46) }
                    }.transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }.padding(12)
        }
        .frame(width: 330, height: 400)
        .background(Color(nsColor: .windowBackgroundColor))
        .onReceive(tick) { _ in
            let step = Int((try? String(contentsOfFile: "/tmp/hushly-demo-step", encoding: .utf8))?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? "0") ?? 0
            let want = min(talk.count, 3 + step)
            if want != shown { withAnimation(.spring(duration: 0.4)) { shown = want } }
        }
    }
}

@main
struct Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        w.title = "Chats"
        w.contentView = NSHostingView(rootView: Chat())
        w.setContentSize(NSSize(width: 330, height: 400))
        let s = NSScreen.main!.frame
        w.setFrameOrigin(NSPoint(x: s.width - 330 - 110, y: s.height - 170 - 430))
        w.makeKeyAndOrderFront(nil)
        app.run()
    }
}
