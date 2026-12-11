import SwiftUI
import UIKit

// MARK: - Goals: sharing, Goals stickers and the goal moments (Dec 11, 2026)
// Mockups GS1 (share this goal), GS2 (stickers on a photo), GS3 (Goals tab in the sticker tray),
// GS4 (goal reached) and GL7 (checkpoint hit). The stickers are drawn here, in the Share card's
// layout points (360 wide), from a snapshot of the goal taken when they're added, so dragging one
// never recomputes anything.

/// What the Share screen opens with (set, then Share is selected; ShareView places it).
enum GoalSharePreset: Equatable {
    case progress(goalId: String)
    case beforeNow(goalId: String)
    case journey(goalId: String)
    case reached(goalId: String)
    case recap(workoutId: String)
}

enum GoalStickerKind: String, CaseIterable, Identifiable {
    case ring, toGo, bar, journey, odds, checkpoint, beforeNow, crushed
    var id: String { rawValue }
    var title: String {
        switch self {
        case .ring: return "Goal ring"
        case .toGo: return "To go"
        case .bar: return "Progress bar"
        case .journey: return "Journey"
        case .odds: return "Odds"
        case .checkpoint: return "Checkpoint"
        case .beforeNow: return "Before & now"
        case .crushed: return "Goal crushed"
        }
    }
}

/// Everything a goal sticker shows, worked out once.
struct GoalStickerData: Equatable {
    var goalId: String
    var title: String            // "SQUAT 315"
    var fraction: Double
    var toGo: String             // "40 LB" · "42%"
    var start: String
    var now: String
    var target: String
    var by: String               // "MAR 1"
    var odds: String             // "✓ LIKELY BY MAR 1"
    var oddsGreen: Bool
    var checkpoint: String       // "CHECKPOINT 6/11 HIT"
    var crushedSub: String       // "11 WEEKS · FROM 250"
    var beforeId: String?
    var nowId: String?
    var beforeDate: String
    var nowDate: String
    var reached: Bool

    @MainActor
    static func make(_ g: SelfGoal, store: AppStore) -> GoalStickerData {
        let d = g.doc
        let p = GoalMath.progress(g, store: store)
        let show = d.showNumbers
        let pct = "\(Int(p.fraction * 100))%"
        let title: String = {
            if !show && d.kind == "bodyweight" { return "MY GOAL" }
            return GoalMath.title(d).uppercased()
        }()
        let toGo: String = {
            if p.fraction >= 1 { return "DONE" }
            if !show { return "\(100 - Int(p.fraction * 100))%" }
            switch d.kind {
            case "reps": return "\(Int(p.toGo.rounded())) REPS"
            case "showUp": return "\(Int(p.toGo)) WKS"
            default: return "\(GoalMath.w(p.toGo)) \(StatsUnits.weightLabel.uppercased())"
            }
        }()
        let pics = GoalPhotos.pair(store: store, since: SelfTrain.date(d.startDate) ?? g.createdAt)
        let start = SelfTrain.date(d.startDate) ?? g.createdAt
        let weeks = max(1, Int(Date().timeIntervalSince(start) / (7 * 86400)))
        let cps = GoalMath.checkpointCount(d)
        let hitNow = d.checkpointsHit.contains(p.checkpointNow)
        return GoalStickerData(
            goalId: g.id, title: title, fraction: p.fraction, toGo: toGo,
            start: show ? GoalMath.valueText(d, p.start) : "0%",
            now: show ? GoalMath.valueText(d, p.current) : pct,
            target: show ? GoalMath.valueText(d, d.target) : "100%",
            by: GoalMath.byText(d, long: false).uppercased(),
            odds: p.odds == .done ? "✓ REACHED" : (p.odds == .likely ? "✓ LIKELY BY \(GoalMath.byText(d, long: false).uppercased())" : p.odds.rawValue.uppercased()),
            oddsGreen: p.odds == .likely || p.odds == .done,
            checkpoint: "CHECKPOINT \(hitNow ? p.checkpointNow : max(0, d.checkpointsHit.max() ?? 0))/\(cps) HIT",
            crushedSub: "\(weeks) WEEK\(weeks == 1 ? "" : "S")\(show ? " · FROM \(GoalMath.valueText(d, p.start))" : "")",
            beforeId: pics.first?.id, nowId: pics.count > 1 ? pics.last?.id : nil,
            beforeDate: pics.first.map { $0.date.formatted(.dateTime.month(.abbreviated).day()).uppercased() } ?? "",
            nowDate: pics.last.map { $0.date.formatted(.dateTime.month(.abbreviated).day()).uppercased() } ?? "",
            reached: p.fraction >= 1 || g.reachedAt != nil)
    }
}

/// One goal sticker, drawn at the card's scale.
struct GoalStickerView: View {
    let kind: GoalStickerKind
    let data: GoalStickerData
    private let ink = Color(hex: 0x111113)

    var body: some View {
        switch kind {
        case .ring:
            HStack(spacing: 10) {
                StaticRing(fraction: data.fraction, size: 56, stroke: 7, center: "\(Int(data.fraction * 100))%")
                VStack(alignment: .leading, spacing: 0) {
                    Text("GOAL").font(BrandFont.body(10, .heavy)).tracking(1.4).foregroundColor(Brand.volt)
                    Text(data.title).font(BrandFont.display(26)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.5)
                }
            }
            .padding(.leading, 10).padding(.trailing, 14).padding(.vertical, 10)
            .background(Capsule().fill(ink.opacity(0.88)))
            .frame(maxWidth: 300)
        case .toGo:
            VStack(spacing: 0) {
                Text(data.toGo).font(BrandFont.display(40)).foregroundColor(Brand.onVolt)
                Text(data.reached ? "GOAL" : "TO GO").font(BrandFont.body(10, .heavy)).tracking(2).foregroundColor(Brand.onVolt)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 16).fill(Brand.volt))
            .rotationEffect(.degrees(-4))
        case .bar:
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(data.start); Spacer(); Text("\(data.now) NOW"); Spacer(); Text(data.target)
                }
                .font(BrandFont.body(11, .heavy)).foregroundColor(ink)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color(hex: 0xE4E4E8))
                        Capsule().fill(Brand.volt).frame(width: max(10, g.size.width * data.fraction))
                    }
                }
                .frame(height: 10)
                Text("\(data.title) BY \(data.by)").font(BrandFont.body(10, .heavy)).tracking(1.2).foregroundColor(Color(hex: 0x8E8E93))
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            .frame(width: 230)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.white))
        case .journey:
            HStack(alignment: .top, spacing: 6) {
                dot(data.start, on: true)
                Rectangle().fill(Brand.volt).frame(width: 30, height: 3).padding(.top, 5)
                dot(data.now, on: true, big: true)
                Line().stroke(Color.white, style: StrokeStyle(lineWidth: 3, dash: [5, 4])).frame(width: 30, height: 3).padding(.top, 5)
                dot(data.target, on: data.reached)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 14).fill(ink.opacity(0.88)))
        case .odds:
            Text(data.odds).font(BrandFont.body(12, .heavy)).tracking(1).foregroundColor(.white)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Capsule().fill(data.oddsGreen ? Color(hex: 0x2FB36B) : Color(hex: 0xF2A03D)))
        case .checkpoint:
            HStack(spacing: 8) {
                Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundColor(Brand.onVolt)
                    .frame(width: 22, height: 22).background(Circle().fill(Brand.volt))
                Text(data.checkpoint).font(BrandFont.body(12, .heavy)).foregroundColor(ink)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Capsule().fill(Color.white))
        case .beforeNow:
            HStack(spacing: 4) {
                photo(data.beforeId, data.beforeDate)
                photo(data.nowId, data.nowDate)
            }
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
        case .crushed:
            VStack(spacing: 0) {
                Text("GOAL CRUSHED").font(BrandFont.body(10, .heavy)).tracking(2.4).foregroundColor(Brand.volt)
                Text(data.title).font(BrandFont.display(38)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.5)
                Text(data.crushedSub).font(BrandFont.body(10, .heavy)).foregroundColor(.white.opacity(0.7))
            }
            .frame(maxWidth: 280)
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 18).fill(ink.opacity(0.88)))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Brand.volt, lineWidth: 3))
            .rotationEffect(.degrees(3))
        }
    }

    private func dot(_ v: String, on: Bool, big: Bool = false) -> some View {
        VStack(spacing: 3) {
            Circle().fill(on ? Brand.volt : Color.clear)
                .overlay(Circle().stroke(on ? Color.clear : Color.white, lineWidth: 2))
                .frame(width: big ? 18 : 12, height: big ? 18 : 12)
            Text(v).font(BrandFont.body(11, .heavy)).foregroundColor(.white).lineLimit(1)
        }
    }

    private func photo(_ id: String?, _ date: String) -> some View {
        ZStack(alignment: .bottom) {
            if let id, let img = GoalPhotos.cached(id) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [Color(hex: 0xC9B8A8), Color(hex: 0x8D7F73)], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            Text(date).font(BrandFont.body(8, .heavy)).foregroundColor(.white).shadow(radius: 2).padding(.bottom, 3)
        }
        .frame(width: 54, height: 68)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private struct Line: Shape {
        func path(in r: CGRect) -> Path { Path { p in p.move(to: CGPoint(x: 0, y: r.midY)); p.addLine(to: CGPoint(x: r.maxX, y: r.midY)) } }
    }
}

/// A ring with no animation (stickers are exported as pictures).
struct StaticRing: View {
    let fraction: Double
    var size: CGFloat = 56
    var stroke: CGFloat = 7
    var center = ""
    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.14), lineWidth: stroke)
            Circle().trim(from: 0, to: max(0.001, fraction)).stroke(Brand.volt, style: StrokeStyle(lineWidth: stroke, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(center).font(BrandFont.display(size * 0.3)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.5).padding(stroke)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - GS3 · The Goals tab in the sticker tray

struct GoalStickerGrid: View {
    private var store: AppStore { AppStore.shared }
    @ObservedObject private var st = SelfTrain.shared
    let onAdd: (ShareItemKind) -> Void
    @State private var goalId: String?
    @State private var photosReady = false

    private var goal: SelfGoal? { st.activeGoals.first { $0.id == goalId } ?? st.mainGoal ?? st.activeGoals.first }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let g = goal {
                let data = GoalStickerData.make(g, store: store)
                Menu {
                    ForEach(st.activeGoals) { x in Button(GoalMath.title(x.doc)) { goalId = x.id } }
                } label: {
                    HStack {
                        Text("\(GoalMath.title(g.doc).uppercased()) · tap to switch goal").font(.system(size: 12, weight: .heavy)).tracking(1)
                            .foregroundColor(.white.opacity(0.6))
                        Spacer()
                        Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold)).foregroundColor(.white)
                    }
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(GoalStickerKind.allCases.filter { $0 != .crushed || data.reached }) { k in
                        Button { onAdd(.goal(k, data)) } label: {
                            VStack(spacing: 6) {
                                GoalStickerView(kind: k, data: data)
                                    .scaleEffect(scale(k))
                                    .frame(maxWidth: .infinity).frame(height: 110)
                                    .background(RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.17)))
                                    .clipShape(RoundedRectangle(cornerRadius: 16))
                                Text(k.title).font(.system(size: 11, weight: .heavy)).foregroundColor(.white)
                            }
                        }
                        .buttonStyle(.plain)
                        .id("\(k.rawValue)-\(photosReady)")
                    }
                }
            } else {
                Text("Set a goal in Goals and its stickers show up here.").font(.system(size: 13)).foregroundColor(.white.opacity(0.6))
            }
        }
        .task(id: goal?.id) {
            guard let g = goal else { return }
            for p in GoalPhotos.pair(store: store, since: SelfTrain.date(g.doc.startDate) ?? g.createdAt) { _ = await GoalPhotos.image(p) }
            photosReady = true
        }
    }

    private func scale(_ k: GoalStickerKind) -> CGFloat {
        switch k {
        case .ring: return 0.55
        case .toGo: return 0.8
        case .bar: return 0.6
        case .journey: return 0.72
        case .odds: return 0.85
        case .checkpoint: return 0.72
        case .beforeNow: return 0.95
        case .crushed: return 0.55
        }
    }
}

// MARK: - GS1 · Share this goal

struct GoalShareSheet: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var st = SelfTrain.shared
    @Environment(\.dismiss) private var dismiss
    let goalId: String

    private var g: SelfGoal? { st.goals.first { $0.id == goalId } }

    var body: some View {
        ScrollView {
            if let g {
                let data = GoalStickerData.make(g, store: store)
                VStack(alignment: .leading, spacing: 12) {
                    Text("Share this goal").font(BrandFont.display(30)).foregroundColor(Brand.text)
                    option(.ring, data, "Progress card", "Your photo with the goal ring and \(g.doc.showNumbers ? "pounds" : "how much is left") to go") { openEditor(.progress(goalId: goalId)) }
                    option(.beforeNow, data, "Before & now", "Your first and latest photos with the progress bar") { openEditor(.beforeNow(goalId: goalId)) }
                    option(.journey, data, "The journey", "Start → now → goal, plus the odds") { openEditor(.journey(goalId: goalId)) }
                    if data.reached {
                        option(.crushed, data, "Goal crushed", "The big one, for when you got there") { openEditor(.reached(goalId: goalId)) }
                    }
                    VStack(spacing: 0) {
                        toggle("Ask to share at milestones", "A share card pops up after each milestone", g.doc.shareAtMilestones) { v in
                            var d = g.doc; d.shareAtMilestones = v; st.updateGoal(g.id, doc: d)
                        }
                        toggle("Show my numbers", "Off: stickers show % and “to go” only, never the weight", g.doc.showNumbers) { v in
                            var d = g.doc; d.showNumbers = v; st.updateGoal(g.id, doc: d)
                        }
                    }
                    .card(padding: 14)
                    Text("Each opens the Share editor with the stickers already placed. Move, resize or remove them.")
                        .font(BrandFont.body(12)).foregroundColor(Brand.mute)
                }
                .padding(20).padding(.top, 10)
            }
        }
        .sheetFitsScrollContent()
        .background(Brand.bg.ignoresSafeArea())
        .task {
            guard let g else { return }
            for p in GoalPhotos.pair(store: store, since: SelfTrain.date(g.doc.startDate) ?? g.createdAt) { _ = await GoalPhotos.image(p) }
        }
    }

    private func openEditor(_ p: GoalSharePreset) {
        st.sharePreset = p
        dismiss()
        store.select(.share)
    }

    private func option(_ k: GoalStickerKind, _ d: GoalStickerData, _ t: String, _ s: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    RadialGradient(colors: [Color(hex: 0x6B6F78), Color(hex: 0x2A2C31), Color(hex: 0x0D0E10)], center: .topLeading, startRadius: 4, endRadius: 120)
                    GoalStickerView(kind: k, data: d).scaleEffect(0.3)
                }
                .frame(width: 74, height: 92).clipShape(RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 3) {
                    Text(t).font(BrandFont.body(15, .heavy)).foregroundColor(Brand.text)
                    Text(s).font(BrandFont.body(12)).foregroundColor(Brand.mute).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundColor(SelfStyle.dash)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 18).fill(Brand.card))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Brand.line, lineWidth: 1))
        }
        .buttonStyle(PressableStyle())
    }

    private func toggle(_ t: String, _ s: String, _ on: Bool, _ set: @escaping (Bool) -> Void) -> some View {
        Toggle(isOn: Binding(get: { on }, set: set)) {
            VStack(alignment: .leading, spacing: 2) {
                Text(t).font(BrandFont.body(14, .heavy)).foregroundColor(Brand.text)
                Text(s).font(BrandFont.body(12)).foregroundColor(Brand.mute)
            }
        }
        .tint(Brand.volt)
        .padding(.vertical, 10)
    }
}

/// Where a preset's stickers go on the card (fractions of the card's width and height).
enum GoalSharePlacement {
    @MainActor
    static func items(_ preset: GoalSharePreset, store: AppStore) -> [(ShareItemKind, CGPoint, Double)] {
        func goal(_ id: String) -> SelfGoal? { SelfTrain.shared.goals.first { $0.id == id } }
        switch preset {
        case .progress(let id):
            guard let g = goal(id) else { return [] }
            let d = GoalStickerData.make(g, store: store)
            return [(.goal(.ring, d), CGPoint(x: 0.42, y: 0.18), 0), (.goal(.toGo, d), CGPoint(x: 0.7, y: 0.4), -4),
                    (.goal(.journey, d), CGPoint(x: 0.4, y: 0.74), 0), (.goal(.odds, d), CGPoint(x: 0.36, y: 0.83), 0)]
        case .beforeNow(let id):
            guard let g = goal(id) else { return [] }
            let d = GoalStickerData.make(g, store: store)
            return [(.goal(.beforeNow, d), CGPoint(x: 0.5, y: 0.26), -3), (.goal(.bar, d), CGPoint(x: 0.5, y: 0.8), 0)]
        case .journey(let id):
            guard let g = goal(id) else { return [] }
            let d = GoalStickerData.make(g, store: store)
            return [(.goal(.ring, d), CGPoint(x: 0.45, y: 0.2), 0), (.goal(.journey, d), CGPoint(x: 0.5, y: 0.66), 0),
                    (.goal(.checkpoint, d), CGPoint(x: 0.5, y: 0.75), 0), (.goal(.odds, d), CGPoint(x: 0.5, y: 0.83), 0)]
        case .reached(let id):
            guard let g = goal(id) else { return [] }
            let d = GoalStickerData.make(g, store: store)
            return [(.goal(.crushed, d), CGPoint(x: 0.5, y: 0.26), 3), (.goal(.journey, d), CGPoint(x: 0.5, y: 0.78), 0)]
        case .recap:
            return [(.data(.workout, ShareDataKind.workout.defaultStyle), CGPoint(x: 0.5, y: 0.3), -3),
                    (.data(.sessionPRs, ShareDataKind.sessionPRs.defaultStyle), CGPoint(x: 0.5, y: 0.76), 2)]
        }
    }

    /// The card's photo: the newest progress photo for a goal card (else the camera opens as usual).
    @MainActor
    static func photo(_ preset: GoalSharePreset, store: AppStore) async -> UIImage? {
        switch preset {
        case .progress, .journey, .reached:
            guard let p = store.photos.sorted(by: { $0.date < $1.date }).last else { return nil }
            return await GoalPhotos.image(p)
        case .beforeNow(let id):
            if let g = SelfTrain.shared.goals.first(where: { $0.id == id }) {
                for p in GoalPhotos.pair(store: store, since: SelfTrain.date(g.doc.startDate) ?? g.createdAt) { _ = await GoalPhotos.image(p) }
            }
            return nil
        case .recap:
            return nil
        }
    }
}

// MARK: - The moments: checkpoint hit (in the workout), milestone, goal reached

/// GL7: drops in at the top of the workout card when a set hits this week's checkpoint.
struct GoalCheckpointHitBanner: View {
    @EnvironmentObject var store: AppStore
    let moment: GoalMoment
    let done: () -> Void
    @State private var shown = false

    var body: some View {
        if case .checkpoint(let gid, let idx, let of, let text) = moment,
           let g = SelfTrain.shared.goals.first(where: { $0.id == gid }) {
            HStack(spacing: 12) {
                StaticRing(fraction: 1, size: 64, stroke: 8, center: "✓")
                VStack(alignment: .leading, spacing: 2) {
                    Text("CHECKPOINT HIT").font(BrandFont.body(11, .heavy)).tracking(1.2).foregroundColor(Brand.volt)
                    Text("\(text) ✓").font(BrandFont.display(26)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.6)
                    Text("\(GoalMath.title(g.doc)) · \(idx) of \(of) · still on pace").font(BrandFont.body(12)).foregroundColor(.white.opacity(0.7))
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .background(ZStack {
                RoundedRectangle(cornerRadius: 22).fill(GoalStyle.ink)
                Circle().fill(Brand.volt).frame(width: 180, height: 180).blur(radius: 60).opacity(0.35).offset(x: 120, y: -50)
            }.clipShape(RoundedRectangle(cornerRadius: 22)))
            .overlay(CelebrationConfetti(pieces: 50, loop: false).clipShape(RoundedRectangle(cornerRadius: 22)).allowsHitTesting(false))
            .shadow(color: .black.opacity(0.3), radius: 16, y: 6)
            .padding(.horizontal, 16)
            .offset(y: shown ? 0 : -220)
            .onTapGesture { hide() }
            .onAppear {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                withAnimation(.spring(response: 0.5, dampingFraction: 0.72)) { shown = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 3.6) { hide() }
            }
        }
    }

    private func hide() {
        withAnimation(.easeIn(duration: 0.25)) { shown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { done() }
    }
}

/// A milestone (an award on the goal's way) or the goal reached: the full celebration (GS4).
struct GoalMomentView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var st = SelfTrain.shared
    @Environment(\.dismiss) private var dismiss
    let moment: GoalMoment
    @State private var ring: Double = 0
    @State private var newGoal = false

    private var g: SelfGoal? { st.goals.first { $0.id == moment.goalId } }

    var body: some View {
        ZStack {
            Brand.bg.ignoresSafeArea()
            CelebrationConfetti(pieces: 180, loop: true).ignoresSafeArea()
            if let g {
                VStack(spacing: 10) {
                    Spacer(minLength: 20)
                    switch moment {
                    case .reached:
                        reached(g)
                    case .milestone(_, let i, let v):
                        milestone(g, i, v)
                    case .checkpoint(_, let i, let of, let text):
                        milestoneLike(title: "CHECKPOINT \(i) OF \(of)", big: text, sub: "\(GoalMath.title(g.doc)) · still on pace")
                    }
                    Spacer(minLength: 20)
                    buttons(g)
                }
                .padding(.horizontal, 30).padding(.bottom, 30)
            }
        }
        .sheet(isPresented: $newGoal, onDismiss: { dismiss() }) { NewGoalSheet().environmentObject(store).presentationDragIndicator(.visible) }
    }

    private func reached(_ g: SelfGoal) -> some View {
        let p = GoalMath.progress(g, store: store)
        let start = SelfTrain.date(g.doc.startDate) ?? g.createdAt
        let weeks = max(1, Int(Date().timeIntervalSince(start) / (7 * 86400)))
        let prs = g.doc.exercise.map { ex in store.personalRecords.filter { $0.exercise == ex && $0.date >= start }.count } ?? 0
        let early: String = {
            guard let by = SelfTrain.date(g.doc.by) else { return "" }
            let days = Int(by.timeIntervalSince(Date()) / 86400)
            return days > 0 ? ", \(days) day\(days == 1 ? "" : "s") ahead of plan" : ""
        }()
        return VStack(spacing: 10) {
            ZStack {
                Circle().fill(Brand.volt).frame(width: 200, height: 200).blur(radius: 50).opacity(0.25)
                GoalRing(fraction: 1, size: 200, stroke: 18, center: GoalMath.valueText(g.doc, g.doc.target), sub: "\(GoalMath.unit(g.doc).uppercased()) · DONE", dark: false)
            }
            .frame(width: 240, height: 240)
            Text("GOAL REACHED").font(BrandFont.body(11, .heavy)).tracking(3).foregroundColor(Brand.text)
            Text(GoalMath.title(g.doc)).font(BrandFont.display(48)).foregroundColor(Brand.text).lineLimit(2).minimumScaleFactor(0.6)
                .multilineTextAlignment(.center)
            Text("From \(GoalMath.valueText(g.doc, p.start)) in \(weeks) week\(weeks == 1 ? "" : "s")\(early).\(prs > 0 ? " \(prs) PR\(prs == 1 ? "" : "s") on the way." : "")")
                .font(BrandFont.body(14)).foregroundColor(Brand.mute).multilineTextAlignment(.center)
        }
    }

    private func milestone(_ g: SelfGoal, _ i: Int, _ v: Double) -> some View {
        milestoneLike(title: "MILESTONE \(i) OF 5", big: GoalMath.valueText(g.doc, v, unit: g.doc.kind == "lift" || g.doc.kind == "bodyweight"),
                      sub: "\(GoalMath.title(g.doc)) · \(Int(GoalMath.progress(g, store: store).fraction * 100))% of the way")
    }

    private func milestoneLike(title: String, big: String, sub: String) -> some View {
        VStack(spacing: 10) {
            CelebrationBadge(size: 120, box: 250) {
                Image(systemName: "flag.checkered").font(.system(size: 46, weight: .bold))
            }
            Text(title).font(BrandFont.body(11, .heavy)).tracking(3).foregroundColor(Brand.text)
            Text(big).font(BrandFont.display(48)).foregroundColor(Brand.text).lineLimit(1).minimumScaleFactor(0.5)
            Text(sub).font(BrandFont.body(14)).foregroundColor(Brand.mute).multilineTextAlignment(.center)
        }
    }

    @ViewBuilder
    private func buttons(_ g: SelfGoal) -> some View {
        VStack(spacing: 12) {
            if case .reached = moment {
                Button { share(.reached(goalId: g.id)) } label: { Label("Show it off", systemImage: "square.and.arrow.up") }
                    .buttonStyle(DSButtonStyle(kind: .primary))
                Button { newGoal = true } label: { Label("Set the next goal", systemImage: "flag.fill") }
                    .buttonStyle(DSButtonStyle(kind: .secondary))
                Button("Not now") { dismiss() }.font(BrandFont.body(14, .semibold)).foregroundColor(Brand.mute)
            } else {
                if g.doc.shareAtMilestones {
                    Button { share(.progress(goalId: g.id)) } label: { Label("Share it", systemImage: "square.and.arrow.up") }
                        .buttonStyle(DSButtonStyle(kind: .primary))
                }
                Button(g.doc.shareAtMilestones ? "Not now" : "Keep going") { dismiss() }
                    .buttonStyle(DSButtonStyle(kind: g.doc.shareAtMilestones ? .secondary : .primary))
            }
        }
    }

    private func share(_ p: GoalSharePreset) {
        st.sharePreset = p
        dismiss()
        store.select(.share)
    }
}
