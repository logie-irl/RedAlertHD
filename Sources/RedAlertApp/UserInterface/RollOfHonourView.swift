import SwiftUI
import AppKit
import GameCore

/// After the battle: the names of every unit wiped out, both sides, rolling slowly up the screen
/// between two rows of graves. Original artwork drawn in code.
struct RollOfHonourView: View {
    let fallen: [FallenUnit]
    let winner: Side
    /// The army in each seat (the bottom seat is French in the French Army battles).
    var nations: [Side: Nation] = [.british: .british, .german: .german]
    let battle: String
    let turns: Int
    let onDone: () -> Void
    let onExit: () -> Void

    @State private var started = Date()
    @State private var finished = false
    /// Once the roll has come to rest, how far the reader has scrolled back up it.
    @State private var scrollBack: CGFloat = 0
    @State private var viewHeight: CGFloat = 800
    @State private var scrollMonitor: Any?
    private let speed: Double = 38          // points per second
    private let lineHeight: CGFloat = 58

    private var contentHeight: CGFloat { 260 + CGFloat(max(1, fallen.count)) * lineHeight + 220 }

    /// How far the roll has to climb before its closing lines sit in view.
    private func fullTravel(_ height: CGFloat) -> CGFloat { contentHeight + height * 0.38 }

    /// Jump to the closing lines.
    private func skip(height: CGFloat) {
        started = Date().addingTimeInterval(-Double(fullTravel(height)) / speed)
        withAnimation(.easeIn(duration: 0.5)) { finished = true }
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(colors: [Color(red: 0.03, green: 0.04, blue: 0.07), Color(red: 0.10, green: 0.09, blue: 0.08)],
                               startPoint: .top, endPoint: .bottom)
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                    let t = timeline.date.timeIntervalSince(started)
                    let travel = min(CGFloat(t * speed), fullTravel(geo.size.height)) - (finished ? scrollBack : 0)
                    // The roll is far taller than the window. It is laid over a window-sized base so its
                    // height cannot stretch the screen and push the controls out of sight.
                    Color.clear.overlay(alignment: .top) {
                        roll
                            .frame(width: min(900, geo.size.width * 0.8))
                            .fixedSize(horizontal: false, vertical: true)
                            .offset(y: geo.size.height - travel)
                    }
                }
                // Names fade as they reach the top and as they rise from the bottom.
                VStack(spacing: 0) {
                    LinearGradient(colors: [Color(red: 0.03, green: 0.04, blue: 0.07), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 110)
                    Spacer()
                    LinearGradient(colors: [.clear, Color(red: 0.10, green: 0.09, blue: 0.08)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 110)
                }
                .allowsHitTesting(false)
                // Controls sit outside the animated part so they always take a click.
                VStack {
                    Spacer()
                    if finished {
                      HStack(spacing: 22) {
                        Button("Back to the battlefield", action: onDone)
                            .buttonStyle(.plain)
                            .font(Palette.body(14)).foregroundStyle(Palette.text)
                        // Drawn in the game's own brass and parchment, not the system's blue.
                        Button(action: onExit) {
                            Text("MAIN MENU").font(Palette.title(17)).tracking(3)
                                .foregroundStyle(Color(red: 0.10, green: 0.08, blue: 0.05))
                                .padding(.horizontal, 38).padding(.vertical, 11)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(LinearGradient(colors: [Color(red: 0.88, green: 0.78, blue: 0.52), Palette.accent, Color(red: 0.62, green: 0.52, blue: 0.30)],
                                                             startPoint: .top, endPoint: .bottom))
                                )
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.black.opacity(0.55), lineWidth: 1))
                                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.white.opacity(0.18), lineWidth: 1).padding(2))
                                .shadow(color: .black.opacity(0.6), radius: 5, y: 2)
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut(.defaultAction)
                      }
                        .transition(.opacity)
                        .padding(.bottom, 8)
                        Text("Scroll to read the roll again").font(Palette.body(11)).foregroundStyle(Palette.dim)
                            .padding(.bottom, 20)
                    } else {
                        HStack(spacing: 22) {
                            Button("Back to the battlefield", action: onDone)
                            Button("Skip to the end") { skip(height: geo.size.height) }
                        }
                        .buttonStyle(.plain)
                        .font(Palette.body(12)).foregroundStyle(Palette.dim)
                        .padding(.bottom, 18)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            // When the last line has come to rest, offer the way back to the main menu.
            .task(id: geo.size.height) {
                viewHeight = geo.size.height
                let seconds = Double(fullTravel(geo.size.height)) / speed + 1
                let left = seconds - Date().timeIntervalSince(started)
                if left > 0 { try? await Task.sleep(nanoseconds: UInt64(left * 1_000_000_000)) }
                if !Task.isCancelled { withAnimation(.easeIn(duration: 0.8)) { finished = true } }
            }
        }
        .clipped()
        .onAppear {
            started = Date()
            SoundFX.shared.stopAmbience()
            SoundFX.shared.startMusic(.lament)
            // The roll is drawn, not a scroll view, so the wheel and trackpad are read directly.
            scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
                if finished {
                    let step = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 12)
                    let limit = max(0, fullTravel(viewHeight) - viewHeight * 0.45)
                    scrollBack = min(limit, max(0, scrollBack + step))
                }
                return event
            }
        }
        .onDisappear {
            SoundFX.shared.stopMusic()
            if let m = scrollMonitor { NSEvent.removeMonitor(m) }
            scrollMonitor = nil
        }
        .accessibilityLabel("Roll of honour: \(fallen.count) units lost")
    }

    private var roll: some View {
        VStack(spacing: 0) {
            // Two large headstones stand either side of the title and pass up the screen with it.
            HStack(alignment: .bottom, spacing: 28) {
                Headstone().frame(width: 130, height: 200)
                VStack(spacing: 10) {
                    Text("ROLL OF HONOUR").font(Palette.title(40)).tracking(6).foregroundStyle(Palette.accent)
                        .lineLimit(1).minimumScaleFactor(0.5)
                    Text(battle.uppercased()).font(Palette.title(15)).tracking(3).foregroundStyle(Palette.text)
                        .multilineTextAlignment(.center)
                    Text("Won by the \((nations[winner] ?? Nation.standard(for: winner)).displayName) in \(turns) turn\(turns == 1 ? "" : "s")")
                        .font(Palette.body(14)).foregroundStyle(Palette.dim)
                    Rectangle().fill(Palette.accent.opacity(0.5)).frame(width: 180, height: 1).padding(.top, 8)
                }
                .frame(maxWidth: .infinity)
                Headstone().frame(width: 130, height: 200)
            }
            .frame(height: 260)

            if fallen.isEmpty {
                Text("No unit was lost on either side.")
                    .font(Palette.body(18)).foregroundStyle(Palette.text).frame(height: lineHeight)
            } else {
                ForEach(Array(fallen.enumerated()), id: \.offset) { _, f in
                    VStack(spacing: 3) {
                        Text(f.name).font(Palette.title(19)).foregroundStyle(Palette.text)
                            .lineLimit(1).minimumScaleFactor(0.6)
                        HStack(spacing: 8) {
                            SideEmblem(side: f.side, height: 10)
                            Text("\(f.kind.def.name) · fell on turn \(f.turn)")
                                .font(Palette.body(12)).foregroundStyle(Palette.dim)
                        }
                    }
                    .frame(height: lineHeight)
                }
            }

            VStack(spacing: 8) {
                Rectangle().fill(Palette.accent.opacity(0.5)).frame(width: 180, height: 1)
                Text(tally).font(Palette.body(14)).foregroundStyle(Palette.text)
                Text("At the going down of the sun and in the morning").font(Palette.body(13)).italic().foregroundStyle(Palette.dim)
            }
            .frame(height: 220)
        }
    }

    private var tally: String {
        let b = fallen.filter { $0.side == .british }.count
        let g = fallen.filter { $0.side == .german }.count
        let bottom = (nations[.british] ?? .british).adjective, top = (nations[.german] ?? .german).adjective
        return "\(bottom) units lost: \(b)   ·   \(top) units lost: \(g)"
    }
}

/// One large round-topped headstone on a turf mound, drawn in code.
private struct Headstone: View {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width * 0.66, h = size.height * 0.80
            let x = size.width / 2, base = size.height * 0.90
            var mound = Path()
            mound.addEllipse(in: CGRect(x: x - size.width * 0.5, y: base - 12, width: size.width, height: size.height * 0.16))
            ctx.fill(mound, with: .color(Color(red: 0.12, green: 0.16, blue: 0.10)))
            var p = Path()
            p.move(to: CGPoint(x: x - w / 2, y: base))
            p.addLine(to: CGPoint(x: x - w / 2, y: base - h + w / 2))
            p.addArc(center: CGPoint(x: x, y: base - h + w / 2), radius: w / 2, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            p.addLine(to: CGPoint(x: x + w / 2, y: base))
            p.closeSubpath()
            ctx.fill(p.offsetBy(dx: 7, dy: 4), with: .color(.black.opacity(0.5)))
            ctx.fill(p, with: .linearGradient(Gradient(colors: [Color(white: 0.78), Color(white: 0.48)]),
                                              startPoint: CGPoint(x: x - w / 2, y: base - h), endPoint: CGPoint(x: x + w / 2, y: base)))
            ctx.stroke(p, with: .color(Color(white: 0.20)), lineWidth: 1.5)
            // An incised cross, three lines of lettering, and weathering near the foot.
            var mark = Path()
            mark.move(to: CGPoint(x: x, y: base - h * 0.84)); mark.addLine(to: CGPoint(x: x, y: base - h * 0.54))
            mark.move(to: CGPoint(x: x - w * 0.17, y: base - h * 0.73)); mark.addLine(to: CGPoint(x: x + w * 0.17, y: base - h * 0.73))
            for k in 0..<3 {
                let ly = base - h * (0.42 - CGFloat(k) * 0.10)
                let half = w * (k == 2 ? 0.18 : 0.30)
                mark.move(to: CGPoint(x: x - half, y: ly)); mark.addLine(to: CGPoint(x: x + half, y: ly))
            }
            ctx.stroke(mark, with: .color(Color(white: 0.24).opacity(0.85)), lineWidth: 2.2)
            var moss = Path()
            moss.addEllipse(in: CGRect(x: x - w * 0.42, y: base - h * 0.14, width: w * 0.5, height: h * 0.12))
            ctx.fill(moss, with: .color(Color(red: 0.22, green: 0.30, blue: 0.18).opacity(0.45)))
        }
    }
}
