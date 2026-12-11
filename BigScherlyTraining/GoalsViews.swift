import SwiftUI
import Charts
import UIKit

// MARK: - Goals, for self-trained accounts (Dec 11, 2026)
// Mockups GL1–GL7 and SD10, SD11, SD12, SD15. Menu ▸ Progress ▸ Goals (self-trained only).
// A goal also shows up inside the screens they already use, never front and center:
// first card in Home ▸ From your stats, first card in Stats ▸ Insights, first group in Awards.

enum GoalStyle {
    static let ink = Color(hex: 0x111113)
    static let line = Color(hex: 0x0AA9C2)      // "your est. 1RM" on the charts
}

/// The glowing progress ring.
struct GoalRing: View {
    let fraction: Double
    var size: CGFloat = 150
    var stroke: CGFloat = 14
    var center: String = ""
    var sub: String = ""
    var dark = true
    @State private var shown: Double = 0

    var body: some View {
        ZStack {
            Circle().stroke(dark ? Color.white.opacity(0.12) : Brand.text.opacity(0.1), lineWidth: stroke)
            Circle().trim(from: 0, to: shown)
                .stroke(Brand.volt, style: StrokeStyle(lineWidth: stroke, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: Brand.volt.opacity(0.65), radius: 6)
            VStack(spacing: 0) {
                Text(center).font(BrandFont.display(size * 0.26)).foregroundColor(dark ? .white : Brand.text)
                    .lineLimit(1).minimumScaleFactor(0.5)
                if !sub.isEmpty {
                    Text(sub).font(BrandFont.body(max(9, size * 0.075), .heavy)).tracking(1)
                        .foregroundColor((dark ? Color.white : Brand.text).opacity(0.7))
                }
            }
            .padding(stroke)
        }
        .frame(width: size, height: size)
        .onAppear { withAnimation(.spring(response: 1.1, dampingFraction: 0.8).delay(0.15)) { shown = max(0.001, fraction) } }
        .onChange(of: fraction) { _, f in withAnimation(.spring(response: 0.8)) { shown = max(0.001, f) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Int(fraction * 100)) percent of the way")
    }
}

/// Now and projected, with the goal as a dashed line. Two labelled axes, always.
struct GoalChart: View {
    let doc: GoalDoc
    let p: GoalMath.Progress
    var extra: (points: [(Date, Double)], label: String)? = nil     // What if…: this plan
    var dark = false
    var height: CGFloat = 190

    private struct Pt: Identifiable { let id = UUID(); let d: Date; let v: Double; let s: String }

    private var points: [Pt] {
        var out = p.series.map { Pt(d: $0.0, v: conv($0.1), s: "Your \(doc.kind == "lift" ? "est. 1RM" : "progress")") }
        if let last = p.series.last, let proj = p.projected ?? pace {
            out.append(Pt(d: last.0, v: conv(last.1), s: "At this pace"))
            let end = min(proj, horizon)
            out.append(Pt(d: end, v: conv(valueAt(end, from: last)), s: "At this pace"))
        }
        if let e = extra {
            for x in e.points { out.append(Pt(d: x.0, v: conv(x.1), s: e.label)) }
        }
        return out
    }
    private var horizon: Date { (SelfTrain.date(doc.by) ?? Date()).addingTimeInterval(14 * 86400) }
    private var pace: Date? { p.perWeek == nil ? nil : horizon }
    private func valueAt(_ d: Date, from last: (Date, Double)) -> Double {
        guard let r = p.perWeek else { return last.1 }
        let v = last.1 + r * d.timeIntervalSince(last.0) / (7 * 86400)
        return p.down ? max(doc.target, v) : min(doc.target + abs(doc.target - p.start) * 0.1, v)
    }
    private func conv(_ v: Double) -> Double { doc.kind == "lift" || doc.kind == "bodyweight" ? StatsUnits.weight(v) : v }

    var body: some View {
        let mu = dark ? Color.white.opacity(0.55) : Brand.mute
        let tx = dark ? Color.white : Brand.text
        Chart {
            ForEach(points) { pt in
                LineMark(x: .value("Week", pt.d), y: .value(GoalMath.chartLabel(doc), pt.v))
                    .foregroundStyle(by: .value("Line", pt.s))
                    .lineStyle(StrokeStyle(lineWidth: pt.s.hasPrefix("Your") ? 3 : 2, lineCap: .round,
                                           dash: pt.s == "At this pace" ? [5, 5] : []))
                if pt.s.hasPrefix("Your") {
                    PointMark(x: .value("Week", pt.d), y: .value(GoalMath.chartLabel(doc), pt.v))
                        .foregroundStyle(by: .value("Line", pt.s)).symbolSize(28)
                }
            }
            RuleMark(y: .value("Goal", conv(doc.target)))
                .foregroundStyle(tx).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .annotation(position: .top, alignment: .trailing) {
                    Text("Goal \(GoalMath.valueText(doc, doc.target))").font(BrandFont.body(9, .heavy)).foregroundColor(tx)
                }
        }
        .chartForegroundStyleScale(domain: domain, range: range)
        .chartXAxisLabel(position: .bottom, alignment: .center) { Text("Week").font(BrandFont.body(9)).foregroundColor(mu) }
        .chartYAxisLabel(position: .leading, alignment: .center) { Text(GoalMath.chartLabel(doc)).font(BrandFont.body(9)).foregroundColor(mu) }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine().foregroundStyle(mu.opacity(0.15))
                AxisValueLabel(format: .dateTime.month(.abbreviated).day()).foregroundStyle(mu)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine().foregroundStyle(mu.opacity(0.15))
                AxisValueLabel().foregroundStyle(mu)
            }
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .chartLegend(position: .bottom, alignment: .leading)
        .frame(height: height)
    }

    private var domain: [String] {
        var d = ["Your \(doc.kind == "lift" ? "est. 1RM" : "progress")", "At this pace"]
        if let e = extra { d.append(e.label) }
        return d
    }
    private var range: [Color] {
        var r: [Color] = [dark ? .white : GoalStyle.line, dark ? Color.white.opacity(0.45) : SelfStyle.dash]
        if extra != nil { r.append(Brand.volt) }
        return r
    }
}

/// Small tag: "Likely by Mar 1", "At risk".
struct GoalOddsTag: View {
    let odds: GoalMath.Odds
    var text: String? = nil
    var onDark = false
    var body: some View {
        Text(text ?? odds.rawValue).font(BrandFont.body(11, .heavy))
            .foregroundColor(onDark ? .white : Brand.text)
            .padding(.horizontal, 9).padding(.vertical, 3)
            .background(Capsule().fill(odds.color.opacity(onDark ? 0.35 : 0.2)))
            .overlay(Capsule().stroke(odds.color, lineWidth: 1))
            .lineLimit(1)
    }
}

// MARK: - GL1 · Your goals

struct GoalsView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var st = SelfTrain.shared
    @State private var path = NavigationPath()
    @State private var newGoal = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    DSScreenHeader(eyebrow: "Progress", title: "Goals", subtitle: "Set it, chase it, watch it happen.")
                        .staggeredAppear(0)
                    if let main = st.mainGoal {
                        Button { path.append(main.id) } label: { hero(main) }.buttonStyle(PressableStyle()).staggeredAppear(1)
                    } else {
                        empty.staggeredAppear(1)
                    }
                    let others = st.activeGoals.filter { $0.id != st.mainGoal?.id }
                    if !others.isEmpty {
                        DSSectionHeader(title: "ALSO CHASING", subtitle: "\(others.count) goal\(others.count == 1 ? "" : "s")")
                        ForEach(others) { g in
                            Button { path.append(g.id) } label: { row(g) }.buttonStyle(PressableStyle())
                        }
                    }
                    Button { newGoal = true } label: {
                        HStack(spacing: 10) {
                            SelfPlusCircle(size: 32)
                            Text("New goal").font(BrandFont.body(15, .heavy)).foregroundColor(Brand.text)
                        }
                        .frame(maxWidth: .infinity).frame(height: 58)
                        .background(RoundedRectangle(cornerRadius: 20).fill(Brand.volt.opacity(0.07)))
                        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Brand.voltLine, style: StrokeStyle(lineWidth: 2, dash: [7, 5])))
                    }
                    .buttonStyle(PressableStyle())
                    let done = st.goals.filter { $0.reachedAt != nil || $0.archivedAt != nil }
                    if !done.isEmpty {
                        DSSectionHeader(title: "DONE & PUT AWAY")
                        ForEach(done) { g in
                            Button { path.append(g.id) } label: {
                                DSListRow(title: GoalMath.title(g.doc),
                                          subtitle: g.reachedAt.map { "Reached \($0.formatted(.dateTime.month(.abbreviated).day()))" } ?? "Put away",
                                          icon: g.reachedAt != nil ? "star.fill" : "archivebox")
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                }
                .padding(.top, 52).padding(.horizontal, 20).padding(.bottom, 40)
            }
            .background(Brand.bg.ignoresSafeArea())
            .dsTopFade()
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: String.self) { id in GoalDetailView(goalId: id) }
        }
        .sheet(isPresented: $newGoal) { NewGoalSheet().environmentObject(store).presentationDragIndicator(.visible) }
        .onAppear { openRequested() }
        .onChange(of: st.openGoalId) { _, _ in openRequested() }
    }

    private func openRequested() {
        guard let id = st.openGoalId else { return }
        st.openGoalId = nil
        path = NavigationPath()
        path.append(id)
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("NO GOAL YET").font(BrandFont.body(11, .heavy)).tracking(1.4).foregroundColor(Brand.volt)
            Text("What are you chasing?").font(BrandFont.display(32)).foregroundColor(.white)
            Text("A lift, reps at a weight, a body weight, or showing up. You’ll see where you are, where you’re headed, and the odds.")
                .font(BrandFont.body(13)).foregroundColor(.white.opacity(0.7)).fixedSize(horizontal: false, vertical: true)
            Button { newGoal = true } label: { Label("Set a goal", systemImage: "flag.fill") }
                .buttonStyle(DSButtonStyle(kind: .primary))
        }
        .padding(18)
        .background(darkCard)
    }

    private var darkCard: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24).fill(GoalStyle.ink)
            Circle().fill(Brand.volt).frame(width: 220, height: 220).blur(radius: 70).opacity(0.35).offset(x: 140, y: -90)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24))
    }

    private func hero(_ g: SelfGoal) -> some View {
        let p = GoalMath.progress(g, store: store)
        let d = g.doc
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "flag.fill").font(.system(size: 11, weight: .bold)).foregroundColor(Brand.onVolt)
                    .frame(width: 26, height: 26).background(Circle().fill(Brand.volt))
                Text("MAIN GOAL").font(BrandFont.body(11, .heavy)).tracking(1.4).foregroundColor(.white)
                Spacer()
                GoalOddsTag(odds: p.odds, text: p.odds == .likely ? "Likely by \(GoalMath.byText(d, long: false))" : p.odds.rawValue, onDark: true)
            }
            HStack(spacing: 16) {
                GoalRing(fraction: p.fraction, size: 132, stroke: 13, center: "\(Int(p.fraction * 100))%", sub: "OF THE WAY")
                VStack(alignment: .leading, spacing: 4) {
                    Text(GoalMath.title(d)).font(BrandFont.display(32)).foregroundColor(.white).lineLimit(2).minimumScaleFactor(0.6)
                    Text("\(GoalMath.valueText(d, p.current)) now · started \(GoalMath.valueText(d, p.start))")
                        .font(BrandFont.body(13)).foregroundColor(.white.opacity(0.7))
                    Text("\(GoalMath.toGoText(d, p)) · \(weeksLeftText(p))").font(BrandFont.body(13, .heavy)).foregroundColor(Brand.volt)
                }
            }
            HStack(spacing: 8) {
                let cps = GoalMath.checkpoints(g, store: store)
                if let c = cps.first(where: { $0.index == p.checkpointNow }) {
                    pill(c.text, "this week’s checkpoint")
                }
                pill(p.onPaceWeeks > 0 ? "🔥 \(p.onPaceWeeks) wk\(p.onPaceWeeks == 1 ? "" : "s")" : "—", "on pace in a row")
            }
        }
        .padding(18)
        .background(darkCard)
    }

    private func pill(_ big: String, _ small: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(big).font(BrandFont.body(16, .heavy)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.7)
            Text(small).font(BrandFont.body(12)).foregroundColor(.white.opacity(0.8))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.08)))
    }

    private func row(_ g: SelfGoal) -> some View {
        let p = GoalMath.progress(g, store: store)
        return HStack(spacing: 12) {
            GoalRing(fraction: p.fraction, size: 56, stroke: 7, center: "\(Int(p.fraction * 100))%", dark: false)
            VStack(alignment: .leading, spacing: 4) {
                Text(GoalMath.title(g.doc)).font(BrandFont.body(15, .heavy)).foregroundColor(Brand.text).lineLimit(1)
                Text("\(GoalMath.valueText(g.doc, p.current)) → \(GoalMath.valueText(g.doc, g.doc.target))")
                    .font(BrandFont.body(12)).foregroundColor(Brand.mute)
                GoalOddsTag(odds: p.odds)
            }
            Spacer(minLength: 6)
            GoalSparkline(values: p.series.suffix(8).map { $0.1 })
                .frame(width: 80, height: 30)
        }
        .card(padding: 14)
    }

    private func weeksLeftText(_ p: GoalMath.Progress) -> String {
        let w = Int(p.weeksLeft.rounded())
        return w <= 0 ? "due now" : "\(w) week\(w == 1 ? "" : "s") left"
    }
}

/// A tiny trend line.
struct GoalSparkline: View {
    let values: [Double]
    var body: some View {
        GeometryReader { g in
            let lo = values.min() ?? 0, hi = values.max() ?? 1
            let span = max(0.0001, hi - lo)
            Path { path in
                for (i, v) in values.enumerated() {
                    let x = values.count > 1 ? g.size.width * CGFloat(i) / CGFloat(values.count - 1) : 0
                    let y = g.size.height * (1 - CGFloat((v - lo) / span))
                    if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            .stroke(GoalStyle.line, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }
        .opacity(values.count > 1 ? 1 : 0)
    }
}

// MARK: - GL2 + GL3 · One goal

struct GoalDetailView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var st = SelfTrain.shared
    @Environment(\.dismiss) private var dismiss
    let goalId: String
    @State private var showWhatIf = false
    @State private var showStory = false
    @State private var showPlateau = false
    @State private var sharing = false
    @State private var confirmDelete = false
    @State private var before: UIImage?
    @State private var now: UIImage?

    private var g: SelfGoal? { st.goals.first { $0.id == goalId } }

    var body: some View {
        ScrollView {
            if let g {
                let p = GoalMath.progress(g, store: store)
                VStack(alignment: .leading, spacing: 16) {
                    top(g, p)
                    VStack(alignment: .leading, spacing: 16) {
                        oddsCard(p)
                        if let plateau = GoalPlateau.detect(g, store: store) {
                            Button { showPlateau = true } label: { plateauCard(plateau) }.buttonStyle(PressableStyle())
                        }
                        chartCard(g, p)
                        checkpointCard(g, p)
                        DSSectionHeader(title: "YOUR PROGRESS, EVERYWHERE")
                        everywhere(g, p)
                        photosCard(g)
                        let feed = GoalMath.feeders(g.doc, store: store)
                        if !feed.isEmpty {
                            DSSectionHeader(title: "LIFTS THAT FEED IT")
                            feeders(feed)
                        }
                        Button { showStory = true } label: {
                            DSListRow(title: "The story so far", subtitle: "PRs, checkpoints, photos and check-ins, in one scroll", icon: "book.pages")
                        }
                        .buttonStyle(PressableStyle())
                        manage(g)
                    }
                    .padding(.horizontal, 20)
                }
                .padding(.bottom, 40)
            }
        }
        .background(Brand.bg.ignoresSafeArea())
        .ignoresSafeArea(edges: .top)
        .overlay(alignment: .topLeading) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left").font(.system(size: 15, weight: .bold)).foregroundColor(.white)
                    .frame(width: 40, height: 40).background(Circle().fill(Color.white.opacity(0.14)))
            }
            .padding(.leading, 16).padding(.top, 50)        // the screen runs under the status bar
            .accessibilityLabel("Back")
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $showWhatIf) { GoalWhatIfView(goalId: goalId) }
        .navigationDestination(isPresented: $showStory) { GoalStoryView(goalId: goalId) }
        .navigationDestination(isPresented: $showPlateau) { GoalPlateauView(goalId: goalId) }
        .sheet(isPresented: $sharing) { GoalShareSheet(goalId: goalId).environmentObject(store).presentationDragIndicator(.visible) }
        .confirmationDialog("Delete this goal?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { st.deleteGoal(goalId); dismiss() }
        }
        .task { await loadPhotos() }
    }

    // GL2 top: dark, ring, to go, projected
    private func top(_ g: SelfGoal, _ p: GoalMath.Progress) -> some View {
        let d = g.doc
        return ZStack(alignment: .topLeading) {
            GoalStyle.ink
            Circle().fill(Brand.volt).frame(width: 220, height: 220).blur(radius: 70).opacity(0.35).offset(x: 230, y: -40)
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Rectangle().fill(Brand.volt).frame(width: 26, height: 3)
                        Text("GOAL · SET \(g.createdAt.formatted(.dateTime.month(.abbreviated).day()).uppercased())")
                            .font(BrandFont.body(12, .heavy)).tracking(1.2).foregroundColor(.white)
                        Spacer()
                        Button { sharing = true } label: {
                            Image(systemName: "square.and.arrow.up").font(.system(size: 14, weight: .bold)).foregroundColor(Brand.onVolt)
                                .frame(width: 36, height: 36).background(Circle().fill(Brand.volt))
                        }
                        .accessibilityLabel("Share this goal")
                    }
                    Text(GoalMath.title(d)).font(BrandFont.display(50)).foregroundColor(.white).lineLimit(2).minimumScaleFactor(0.5)
                    Text("by \(GoalMath.byText(d))\(d.exercise.map { " · \($0) \(d.kind == "lift" ? "est. 1RM" : "")" } ?? "")")
                        .font(BrandFont.body(13)).foregroundColor(.white.opacity(0.7))
                }
                HStack(spacing: 18) {
                    GoalRing(fraction: p.fraction, size: 150, stroke: 15, center: GoalMath.valueText(d, p.current), sub: "NOW · \(GoalMath.unit(d).uppercased())")
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("TO GO").font(BrandFont.body(11, .heavy)).tracking(1).foregroundColor(.white.opacity(0.6))
                            Text(p.fraction >= 1 ? "Done" : GoalMath.toGoText(d, p).replacingOccurrences(of: " to go", with: ""))
                                .font(BrandFont.display(30)).foregroundColor(Brand.volt).lineLimit(1).minimumScaleFactor(0.6)
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            Text("PROJECTED").font(BrandFont.body(11, .heavy)).tracking(1).foregroundColor(.white.opacity(0.6))
                            Text(p.projected.map { $0.formatted(.dateTime.month(.abbreviated).day()) } ?? "—")
                                .font(BrandFont.display(30)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.6)
                        }
                    }
                }
            }
            .padding(.horizontal, 20).padding(.top, 108).padding(.bottom, 24)
        }
        .clipped()
    }

    private func oddsCard(_ p: GoalMath.Progress) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: p.odds.icon).font(.system(size: 11, weight: .heavy)).foregroundColor(.white)
                    .frame(width: 26, height: 26).background(Circle().fill(p.odds.color))
                Text(p.odds == .likely || p.odds == .possible ? "\(p.odds.rawValue) by \(g.map { GoalMath.byText($0.doc) } ?? "")" : p.odds.rawValue)
                    .font(BrandFont.body(15, .heavy)).foregroundColor(Brand.text)
            }
            Text(p.reason).font(BrandFont.body(13)).foregroundColor(Brand.mute).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 14)
    }

    private func plateauCard(_ r: GoalPlateau.Report) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                .frame(width: 34, height: 34).background(Circle().fill(GoalMath.Odds.atRisk.color))
            VStack(alignment: .leading, spacing: 2) {
                Text("Stalled \(r.weeks) weeks. Let’s find out why").font(BrandFont.body(15, .heavy)).foregroundColor(Brand.text)
                Text("What your data says, and one-tap fixes").font(BrandFont.body(12)).foregroundColor(Brand.mute)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundColor(SelfStyle.dash)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18).fill(Brand.card))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(GoalMath.Odds.atRisk.color, lineWidth: 2))
    }

    private func chartCard(_ g: SelfGoal, _ p: GoalMath.Progress) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("NOW & PROJECTED").font(BrandFont.body(11, .bold)).tracking(1.5).headerPill()
                Spacer()
                if g.doc.kind == "lift" {
                    Button { showWhatIf = true } label: { DSChip(text: "What if…?", icon: "slider.horizontal.3", color: Brand.volt) }
                        .buttonStyle(.plain)
                }
            }
            if p.series.count >= 1 {
                GoalChart(doc: g.doc, p: p)
            } else {
                Text("Your line starts with the first \(g.doc.kind == "bodyweight" ? "check-in" : "logged session").")
                    .font(BrandFont.body(13)).foregroundColor(Brand.mute).frame(height: 80)
            }
        }
        .card(padding: 14)
    }

    private func checkpointCard(_ g: SelfGoal, _ p: GoalMath.Progress) -> some View {
        let cps = GoalMath.checkpoints(g, store: store)
        let c = cps.first { $0.index == p.checkpointNow }
        return VStack(alignment: .leading, spacing: 10) {
            DSSectionHeader(title: "THIS WEEK’S CHECKPOINT")
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Image(systemName: g.doc.checkpointsHit.contains(p.checkpointNow) ? "checkmark" : "flag.fill")
                        .font(.system(size: 15, weight: .bold)).foregroundColor(Brand.onVolt)
                        .frame(width: 36, height: 36).background(Circle().fill(Brand.volt))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c?.text ?? "—").font(BrandFont.display(26)).foregroundColor(Brand.text)
                        Text(checkpointWhere(g)).font(BrandFont.body(12)).foregroundColor(Brand.mute)
                    }
                }
                HStack(spacing: 4) {
                    ForEach(1...max(1, cps.count), id: \.self) { k in
                        Capsule().fill(g.doc.checkpointsHit.contains(k) ? Brand.voltLine : Brand.text.opacity(k == p.checkpointNow ? 0.3 : 0.1))
                            .frame(height: 6)
                    }
                }
                Text("Checkpoint \(p.checkpointNow) of \(cps.count) · \(g.doc.checkpointsHit.count) hit").font(BrandFont.body(11)).foregroundColor(Brand.mute)
            }
            .card(padding: 14)
        }
    }

    /// "Leg Day, Friday · shows on the Squat card in your workout"
    private func checkpointWhere(_ g: SelfGoal) -> String {
        guard let ex = g.doc.exercise else { return g.doc.kind == "bodyweight" ? "Your next check-in" : "Any workouts count" }
        let cal = Calendar.training
        let end = cal.date(byAdding: .day, value: 7, to: cal.trainingWeekStart(Date())) ?? Date()
        if let w = store.workouts.filter({ !$0.completed && $0.date >= cal.startOfDay(for: Date()) && $0.date < end && $0.exercises.contains { $0.name == ex } })
            .sorted(by: { $0.date < $1.date }).first {
            return "\(w.title), \(w.date.formatted(.dateTime.weekday(.wide))) · shows on the \(GoalMath.short(ex)) card in your workout"
        }
        return "Shows on the \(GoalMath.short(ex)) card in your workout"
    }

    private func everywhere(_ g: SelfGoal, _ p: GoalMath.Progress) -> some View {
        let d = g.doc
        let start = SelfTrain.date(d.startDate) ?? g.createdAt
        let cis = store.checkIns.filter { $0.date >= start }
        let bws = cis.sorted { $0.date < $1.date }.compactMap { GoalMath.bodyWeight($0) }
        let bwChange = (bws.last ?? 0) - (bws.first ?? 0)
        let photos = store.photos.filter { $0.date >= start }.count
        let delta = p.current - p.start
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            tile("chart.line.uptrend.xyaxis", "STATS", d.kind == "reps" ? "+\(Int(delta)) reps" : (delta >= 0 ? "+" : "−") + GoalMath.w(abs(delta)) + " \(StatsUnits.weightLabel)",
                 "\(d.kind == "lift" ? "est. 1RM" : GoalMath.unit(d)) since \(start.formatted(.dateTime.month(.abbreviated).day()))") { store.select(.history) }
            tile("trophy.fill", "AWARDS", "\(d.milestonesHit.count) of 5", "goal milestones") { store.select(.awards) }
            tile("checkmark.seal.fill", "CHECK-INS", bws.count >= 2 ? (bwChange >= 0 ? "+" : "−") + GoalMath.w(abs(bwChange)) + " \(StatsUnits.weightLabel)" : "\(cis.count)",
                 bws.count >= 2 ? "body weight, \(cis.count) check-ins" : "since you set it") { store.select(.checkins) }
            tile("photo.fill", "PHOTOS", "\(photos)", photos >= 2 ? "side by side below" : "since you set it") { store.select(.photos) }
        }
    }

    private func tile(_ icon: String, _ t: String, _ v: String, _ s: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: icon).font(.system(size: 12, weight: .bold)).foregroundColor(Brand.text)
                        .frame(width: 28, height: 28).background(Circle().fill(Brand.text.opacity(0.06)))
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundColor(SelfStyle.dash)
                }
                Text(t).font(BrandFont.body(11, .heavy)).tracking(1).foregroundColor(Brand.mute)
                Text(v).font(BrandFont.display(24)).foregroundColor(Brand.text).lineLimit(1).minimumScaleFactor(0.6)
                Text(s).font(BrandFont.body(11)).foregroundColor(Brand.mute).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 18).fill(Brand.card))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Brand.line, lineWidth: 1))
        }
        .buttonStyle(PressableStyle())
    }

    @ViewBuilder
    private func photosCard(_ g: SelfGoal) -> some View {
        let start = SelfTrain.date(g.doc.startDate) ?? g.createdAt
        let pics = GoalPhotos.pair(store: store, since: start)
        if let a = pics.first, let b = pics.last, a.id != b.id {
            Button { store.select(.photos) } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        photo(before, a.date)
                        photo(now, b.date)
                    }
                    let wks = Int(b.date.timeIntervalSince(a.date) / (7 * 86400))
                    Text("\(a.category.isEmpty ? "Photos" : a.category) · \(wks) week\(wks == 1 ? "" : "s") apart · opens Photos")
                        .font(BrandFont.body(12)).foregroundColor(Brand.mute)
                }
                .card(padding: 12)
            }
            .buttonStyle(PressableStyle())
        }
    }

    private func photo(_ img: UIImage?, _ d: Date) -> some View {
        VStack(spacing: 4) {
            Color.clear.aspectRatio(0.8, contentMode: .fit)
                .overlay { if let img { Image(uiImage: img).resizable().scaledToFill() } else { Brand.text.opacity(0.06) } }
                .clipShape(RoundedRectangle(cornerRadius: 12))
            Text(d.formatted(.dateTime.month(.abbreviated).day()).uppercased()).font(BrandFont.body(11, .heavy)).foregroundColor(Brand.mute)
        }
        .frame(maxWidth: .infinity)
    }

    private func loadPhotos() async {
        guard let g else { return }
        let pics = GoalPhotos.pair(store: store, since: SelfTrain.date(g.doc.startDate) ?? g.createdAt)
        guard let a = pics.first, let b = pics.last, a.id != b.id else { return }
        before = await GoalPhotos.image(a)
        now = await GoalPhotos.image(b)
    }

    private func feeders(_ f: [GoalMath.Feeder]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(f) { x in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(x.name).font(BrandFont.body(14, .heavy)).foregroundColor(Brand.text)
                        Text(x.detail).font(BrandFont.body(12)).foregroundColor(Brand.mute)
                    }
                    Spacer()
                    if let c = x.change {
                        GoalOddsTag(odds: c >= 0 ? .possible : .atRisk, text: "\(c >= 0 ? "↑" : "↓") \(GoalMath.w(abs(c))) \(StatsUnits.weightLabel)")
                    } else if !x.inRoutine {
                        GoalOddsTag(odds: .atRisk, text: "Not trained yet")
                    }
                }
                .padding(.vertical, 10)
                Rectangle().fill(Brand.line).frame(height: 1)
            }
            Text("From the exercise library: lifts that build the same pattern. Their trend counts toward the goal.")
                .font(BrandFont.body(12)).foregroundColor(Brand.mute).padding(.top, 10)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card(padding: 14)
    }

    private func manage(_ g: SelfGoal) -> some View {
        VStack(spacing: 10) {
            Button { sharing = true } label: { Label("Share this goal", systemImage: "square.and.arrow.up") }
                .buttonStyle(DSButtonStyle(kind: .primary))
            HStack(spacing: 10) {
                if !g.isMain && g.reachedAt == nil {
                    Button("Make it my main goal") { st.updateGoal(g.id, isMain: true) }
                        .buttonStyle(DSButtonStyle(kind: .secondary))
                }
                Button(g.archivedAt == nil ? "Put it away" : "Bring it back") {
                    st.updateGoal(g.id, archived: g.archivedAt == nil)
                }
                .buttonStyle(DSButtonStyle(kind: .secondary))
            }
            Button("Delete goal", role: .destructive) { confirmDelete = true }
                .font(BrandFont.body(13, .semibold)).padding(.top, 4)
        }
        .padding(.top, 8)
    }
}

/// The first and latest progress photos since a goal began (same pose when possible).
enum GoalPhotos {
    static func pair(store: AppStore, since: Date) -> [ProgressPhoto] {
        let all = store.photos.sorted { $0.date < $1.date }
        let after = all.filter { $0.date >= since.addingTimeInterval(-14 * 86400) }
        guard let last = after.last else { return [] }
        let first = after.first { $0.category == last.category } ?? after.first!
        return [first, last]
    }

    private static var cache: [String: UIImage] = [:]

    static func image(_ p: ProgressPhoto) async -> UIImage? {
        if let c = cache[p.id] { return c }
        let url = APIClient.shared.photoURL(p.id)
        var req = URLRequest(url: url)
        if let token = APIClient.shared.token(for: url.path) { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        guard let reply = try? await URLSession.shared.data(for: req),
              let http = reply.1 as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let img = UIImage(data: reply.0) else { return nil }
        cache[p.id] = img
        return img
    }
    static func cached(_ id: String) -> UIImage? { cache[id] }
}

// MARK: - GL4 · What if…

struct GoalWhatIfView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var st = SelfTrain.shared
    @Environment(\.dismiss) private var dismiss
    let goalId: String
    @State private var plan = GoalMath.Plan(jump: 5, days: 2, sets: 3)
    @State private var base = GoalMath.Plan(jump: 5, days: 2, sets: 3)
    @State private var loaded = false
    @State private var applying = false

    private var g: SelfGoal? { st.goals.first { $0.id == goalId } }

    var body: some View {
        ScrollView {
            if let g {
                let p = GoalMath.progress(g, store: store)
                let gain = GoalMath.weeklyGain(plan, base: base, basePace: p.perWeek)
                let weeks = gain > 0 ? max(0, g.doc.target - p.current) / gain : .infinity
                let date = weeks.isFinite ? Date().addingTimeInterval(weeks * 7 * 86400) : nil
                let baseDate = p.projected
                VStack(alignment: .leading, spacing: 14) {
                    DSScreenHeader(eyebrow: "\(GoalMath.title(g.doc)) · What if…", title: "Try a plan")
                    result(g, p, date: date, baseDate: baseDate, gain: gain)
                    VStack(alignment: .leading, spacing: 18) {
                        slider("Jump each week", "+\(GoalMath.w(plan.jump)) \(StatsUnits.weightLabel)", "now +\(GoalMath.w(base.jump))",
                               value: $plan.jump, range: 2.5...15, step: 2.5)
                        slider("\(GoalMath.short(g.doc.exercise ?? "Lift")) days a week", "\(plan.days)", "now \(base.days)",
                               value: Binding(get: { Double(plan.days) }, set: { plan.days = Int($0) }), range: 1...4, step: 1)
                        slider("Sets per session", "\(plan.sets)", "now \(base.sets)",
                               value: Binding(get: { Double(plan.sets) }, set: { plan.sets = Int($0) }), range: 2...6, step: 1)
                    }
                    .card(padding: 16)
                    if GoalMath.isAggressive(plan) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Image(systemName: "bell.fill").font(.system(size: 11, weight: .bold)).foregroundColor(.white)
                                    .frame(width: 26, height: 26).background(Circle().fill(GoalMath.Odds.atRisk.color))
                                Text("Worth knowing").font(BrandFont.body(14, .heavy)).foregroundColor(Brand.text)
                            }
                            Text("Jumps this big work for a few weeks, then reps start to stall. The odds for this plan: Possible, vs \(p.odds.rawValue) now.")
                                .font(BrandFont.body(12)).foregroundColor(Brand.mute).fixedSize(horizontal: false, vertical: true)
                        }
                        .card(padding: 14)
                    }
                    HStack(spacing: 8) {
                        Button { apply(g) } label: { Label(applying ? "Updating…" : "Use this plan", systemImage: "checkmark") }
                            .buttonStyle(DSButtonStyle(kind: .primary))
                            .disabled(applying || plan == base || routineFor(g) == nil)
                        Button("Reset") { withAnimation { plan = base } }
                            .buttonStyle(DSButtonStyle(kind: .secondary)).frame(width: 110)
                    }
                    if routineFor(g) == nil {
                        Text("Put \(g.doc.exercise ?? "this lift") in a scheduled routine and “Use this plan” rewrites its ramp and schedule.")
                            .font(BrandFont.body(12)).foregroundColor(Brand.mute)
                    }
                }
                .padding(.top, 52).padding(.horizontal, 20).padding(.bottom, 40)
            }
        }
        .background(Brand.bg.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !loaded, let g else { return }
            loaded = true
            base = GoalMath.currentPlan(g.doc); plan = base
        }
    }

    private func result(_ g: SelfGoal, _ p: GoalMath.Progress, date: Date?, baseDate: Date?, gain: Double) -> some View {
        let diff: String = {
            guard let d = date, let b = baseDate else { return "" }
            let w = Int((b.timeIntervalSince(d) / (7 * 86400)).rounded())
            if w > 0 { return "\(w) week\(w == 1 ? "" : "s") sooner" }
            if w < 0 { return "\(-w) week\(w == -1 ? "" : "s") later" }
            return "about the same"
        }()
        var ex: [(Date, Double)] = []
        if let last = p.series.last, gain > 0 {
            let wk = max(0, g.doc.target - last.1) / gain
            ex = [last, (last.0.addingTimeInterval(wk * 7 * 86400), g.doc.target)]
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(date.map { $0.formatted(.dateTime.month(.abbreviated).day()) } ?? "—").font(BrandFont.display(44)).foregroundColor(Brand.volt)
                Text(diff).font(BrandFont.body(14, .bold)).foregroundColor(.white)
            }
            if let b = baseDate { Text("than your current pace (\(b.formatted(.dateTime.month(.abbreviated).day())))").font(BrandFont.body(12)).foregroundColor(.white.opacity(0.7)) }
            GoalChart(doc: g.doc, p: p, extra: ex.isEmpty ? nil : (points: ex, label: "This plan"), dark: true, height: 170)
        }
        .padding(16)
        .background(ZStack {
            RoundedRectangle(cornerRadius: 24).fill(GoalStyle.ink)
            Circle().fill(Brand.volt).frame(width: 220, height: 220).blur(radius: 70).opacity(0.3).offset(x: 140, y: -90)
        }.clipShape(RoundedRectangle(cornerRadius: 24)))
        .animation(.spring(response: 0.4), value: plan)
    }

    private func slider(_ t: String, _ v: String, _ sub: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(t).font(BrandFont.body(14, .heavy)).foregroundColor(Brand.text)
                Spacer()
                Text(v).font(BrandFont.body(14, .heavy)).foregroundColor(Brand.text)
            }
            Slider(value: value, in: range, step: step).tint(Brand.volt)
                .onChange(of: value.wrappedValue) { _, _ in UISelectionFeedbackGenerator().selectionChanged() }
            Text(sub).font(BrandFont.body(11)).foregroundColor(Brand.mute)
        }
    }

    private func routineFor(_ g: SelfGoal) -> SelfRoutine? {
        st.routines.first { r in r.schedule != nil && r.exercises.contains { $0.name == g.doc.exercise } }
    }

    /// Rewrites the routine's ramp (weight jump), set count and days, then reschedules from today.
    private func apply(_ g: SelfGoal) {
        guard var r = routineFor(g), var s = r.schedule, let name = g.doc.exercise else { return }
        applying = true
        Task {
            if let i = r.exercises.firstIndex(where: { $0.name == name }), plan.sets != base.sets, let last = r.exercises[i].sets.last {
                r.exercises[i].sets = Array(repeating: last, count: plan.sets)
                await st.updateRoutine(r)
            }
            s.ramps[name] = SelfRamp(kind: "weight", amount: plan.jump)
            if plan.days != s.days.count {
                var days = s.days.sorted()
                while days.count < plan.days, let free = (1...7).first(where: { d in !days.contains(d) && !days.contains(d - 1) && !days.contains(d + 1) }) ?? (1...7).first(where: { !days.contains($0) }) {
                    days.append(free); days.sort()
                }
                while days.count > max(1, plan.days) { days.removeLast() }
                s.days = days
            }
            // Same start and length: weeks already done stay as they were (the plan skips past days).
            if await st.schedule(r, s) != nil {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                WorkoutActions.shared.show("\(r.name) updated with the new plan")
                base = plan
                dismiss()
            }
            applying = false
        }
    }
}

// MARK: - GL5 · The story so far

struct GoalStoryView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var st = SelfTrain.shared
    let goalId: String

    var body: some View {
        ScrollView {
            if let g = st.goals.first(where: { $0.id == goalId }) {
                let ev = GoalMath.story(g, store: store)
                let start = SelfTrain.date(g.doc.startDate) ?? g.createdAt
                let wks = max(1, Int(Date().timeIntervalSince(start) / (7 * 86400)))
                let sessions = store.workouts.filter { $0.completed && $0.date >= start }.count
                let p = GoalMath.progress(g, store: store)
                VStack(alignment: .leading, spacing: 16) {
                    DSScreenHeader(eyebrow: GoalMath.title(g.doc), title: "The story so far",
                                   subtitle: "\(wks) week\(wks == 1 ? "" : "s") · \(sessions) workout\(sessions == 1 ? "" : "s") · \(g.doc.kind == "reps" ? "+\(Int(p.current - p.start)) reps" : GoalMath.w(abs(p.current - p.start)) + " " + StatsUnits.weightLabel)")
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(ev.enumerated()), id: \.element.id) { i, e in
                            Button { if let t = e.link { store.select(t) } } label: { event(e, last: i == ev.count - 1) }
                                .buttonStyle(.plain)
                                .disabled(e.link == nil)
                        }
                    }
                    .card(padding: 16)
                }
                .padding(.top, 52).padding(.horizontal, 20).padding(.bottom, 40)
            }
        }
        .background(Brand.bg.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }

    private func event(_ e: GoalMath.StoryEvent, last: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 4) {
                Image(systemName: e.icon).font(.system(size: e.big ? 14 : 12, weight: .bold))
                    .foregroundColor(e.big ? Brand.onVolt : Brand.text)
                    .frame(width: e.big ? 34 : 28, height: e.big ? 34 : 28)
                    .background(Circle().fill(e.big ? Brand.volt : Brand.text.opacity(0.07)))
                if !last { Rectangle().fill(Brand.line).frame(width: 2).frame(minHeight: 20) }
            }
            .frame(width: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(e.date.formatted(.dateTime.month(.abbreviated).day()).uppercased()).font(BrandFont.body(11, .heavy)).tracking(1).foregroundColor(Brand.mute)
                Text(e.title).font(BrandFont.body(e.big ? 16 : 14, .heavy)).foregroundColor(Brand.text)
                if !e.detail.isEmpty { Text(e.detail).font(BrandFont.body(12)).foregroundColor(Brand.mute) }
            }
            .padding(.bottom, 18)
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

// MARK: - GL6 · Plateau detective

enum GoalPlateau {
    struct Cause: Identifiable { let id = UUID(); let icon: String; let title: String; let detail: String; let good: Bool }
    struct Report { let weeks: Int; let causes: [Cause] }

    /// A lift or reps goal whose best hasn't moved (within 1%) for 3 weeks, with sessions in them.
    static func detect(_ g: SelfGoal, store: AppStore) -> Report? {
        guard g.reachedAt == nil, g.doc.kind == "lift" || g.doc.kind == "reps" else { return nil }
        let s = GoalMath.series(g.doc, store: store)
        let now = Date()
        let recent = s.filter { $0.0 >= now.addingTimeInterval(-21 * 86400) }
        let before = s.filter { $0.0 < now.addingTimeInterval(-21 * 86400) && $0.0 >= now.addingTimeInterval(-56 * 86400) }
        guard recent.count >= 2, let bestBefore = before.map({ $0.1 }).max(), let bestNow = recent.map({ $0.1 }).max(),
              bestNow <= bestBefore * 1.01 else { return nil }
        return Report(weeks: 3, causes: causes(g, store: store))
    }

    static func causes(_ g: SelfGoal, store: AppStore) -> [Cause] {
        var out: [Cause] = []
        let name = g.doc.exercise ?? ""
        let from = Date().addingTimeInterval(-42 * 86400)
        let planned = store.workouts.filter { $0.date >= from && $0.date <= Date() && $0.exercises.contains { $0.name == name } }
        let done = planned.filter { $0.completed }
        if planned.count > 0 {
            let ok = Double(done.count) / Double(planned.count) >= 0.8
            out.append(Cause(icon: "calendar", title: ok ? "You’re showing up" : "Fewer \(GoalMath.short(name)) days",
                             detail: "\(done.count) of the last \(planned.count) planned", good: ok))
        }
        // Same weight, missed reps
        let sets = done.sorted { $0.date < $1.date }.suffix(3).compactMap { $0.exercises.first { $0.name == name } }.flatMap { $0.sets }
        let missed = sets.filter { ($0.loggedReps ?? 0) < $0.targetReps && $0.loggedReps != nil }
        if !missed.isEmpty {
            let top = sets.compactMap { $0.loggedWeight }.max() ?? 0
            out.append(Cause(icon: "xmark", title: "Same weight, missed reps",
                             detail: "\(missed.count) set\(missed.count == 1 ? "" : "s") short of the target at up to \(GoalMath.w(top)) in the last 3 sessions", good: false))
        }
        // Sleep from check-ins (if their form asks)
        let sleeps = store.checkIns.sorted { $0.date < $1.date }.compactMap { ci -> (Date, Double)? in
            guard let f = ci.fields.first(where: { $0.id.lowercased().contains("sleep") && Double($0.value) != nil }) else { return nil }
            return (ci.date, Double(f.value) ?? 0)
        }
        if sleeps.count >= 3 {
            let recent = sleeps.suffix(2).map { $0.1 }.reduce(0, +) / 2
            let earlier = sleeps.dropLast(2).map { $0.1 }.reduce(0, +) / Double(max(1, sleeps.count - 2))
            out.append(Cause(icon: "moon.fill", title: recent < earlier ? "Sleep is down" : "Sleep is steady",
                             detail: String(format: "%.1f lately, from %.1f (your check-ins)", recent, earlier), good: recent >= earlier))
        }
        // Bar speed from the Watch
        let vs = done.suffix(4).compactMap { w -> Double? in
            guard let ex = w.exercises.first(where: { $0.name == name }) else { return nil }
            let m = ex.sets.compactMap { SetMotionStore.shared.motion(workoutId: w.id, setId: $0.id)?.meanVelocity }
            return m.isEmpty ? nil : m.reduce(0, +) / Double(m.count)
        }
        if vs.count >= 2, let f = vs.first, let l = vs.last {
            let fine = l >= f * 0.95
            out.append(Cause(icon: "bolt.fill", title: fine ? "Bar speed is fine" : "Bar speed is dropping",
                             detail: String(format: "%.2f m/s, from %.2f (Watch)", l, f), good: fine))
        }
        return out
    }
}

struct GoalPlateauView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var st = SelfTrain.shared
    @Environment(\.dismiss) private var dismiss
    let goalId: String
    @State private var working = false

    var body: some View {
        ScrollView {
            if let g = st.goals.first(where: { $0.id == goalId }) {
                let r = GoalPlateau.detect(g, store: store) ?? GoalPlateau.Report(weeks: 3, causes: GoalPlateau.causes(g, store: store))
                VStack(alignment: .leading, spacing: 14) {
                    DSScreenHeader(eyebrow: "\(GoalMath.title(g.doc)) · stalled \(r.weeks) weeks", title: "Let’s find out why")
                    VStack(alignment: .leading, spacing: 0) {
                        Text("WHAT YOUR DATA SAYS").font(BrandFont.body(11, .heavy)).tracking(1.2).foregroundColor(Brand.mute).padding(.bottom, 4)
                        if r.causes.isEmpty {
                            Text("Not enough logged yet to tell. Keep logging and this fills in.").font(BrandFont.body(13)).foregroundColor(Brand.mute).padding(.vertical, 10)
                        }
                        ForEach(r.causes) { c in
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: c.icon).font(.system(size: 12, weight: .bold)).foregroundColor(.white)
                                    .frame(width: 30, height: 30)
                                    .background(Circle().fill(c.good ? GoalMath.Odds.likely.color : GoalMath.Odds.atRisk.color))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.title).font(BrandFont.body(14, .heavy)).foregroundColor(Brand.text)
                                    Text(c.detail).font(BrandFont.body(12)).foregroundColor(Brand.mute)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 12)
                            Rectangle().fill(Brand.line).frame(height: 1)
                        }
                    }
                    .card(padding: 14)
                    if let routine = routine(g) {
                        DSSectionHeader(title: "ONE-TAP FIXES", subtitle: "updates your schedule")
                        fix("Take a lighter week, then come back", "Most likely to work: resets fatigue", primary: true) { lighterWeek(routine) }
                        if let name = g.doc.exercise, let alt = alternative(name) {
                            fix("Swap in \(alt) for 3 weeks", "From the library: same pattern, new stimulus") { swap(routine, name, alt) }
                        }
                        if let name = g.doc.exercise {
                            fix("Slow the ramp to +2.5 \(StatsUnits.weightLabel)", "Smaller steps you can hit every week") { slow(routine, name) }
                        }
                    } else {
                        Text("Put \(g.doc.exercise ?? "this lift") in a scheduled routine and the fixes here update it in one tap.")
                            .font(BrandFont.body(12)).foregroundColor(Brand.mute)
                    }
                    Text("Only from your own data. Nothing changes until you tap.").font(BrandFont.body(12)).foregroundColor(Brand.mute)
                }
                .padding(.top, 52).padding(.horizontal, 20).padding(.bottom, 40)
                .disabled(working)
            }
        }
        .background(Brand.bg.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }

    private func fix(_ t: String, _ s: String, primary: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(t).font(BrandFont.body(14, .heavy)).foregroundColor(primary ? Brand.onVolt : Brand.text)
                    Text(s).font(BrandFont.body(12)).foregroundColor(primary ? Brand.onVolt.opacity(0.8) : Brand.mute)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundColor(primary ? Brand.onVolt : SelfStyle.dash)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16).fill(primary ? Brand.volt : Brand.card))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(primary ? Color.clear : Brand.line, lineWidth: 1))
        }
        .buttonStyle(PressableStyle())
    }

    private func routine(_ g: SelfGoal) -> SelfRoutine? {
        st.routines.first { r in r.schedule != nil && r.exercises.contains { $0.name == g.doc.exercise } }
    }
    private func alternative(_ name: String) -> String? {
        let e = SelfExerciseDraft(name: name, muscleGroup: ExerciseCatalog.shared.items.first { $0.name == name }?.muscleGroup ?? "")
        return SelfTrain.similar(to: e, avoiding: [name.lowercased()])?.name
    }
    private func run(_ r: SelfRoutine, _ s: SelfSchedule, _ done: String) {
        working = true
        Task {
            if await st.schedule(r, s) != nil {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                WorkoutActions.shared.show(done)
                dismiss()
            }
            working = false
        }
    }
    private func lighterWeek(_ r: SelfRoutine) {
        guard var s = r.schedule else { return }
        let cal = Calendar.training
        let next = cal.date(byAdding: .day, value: 7, to: cal.trainingWeekStart(Date())) ?? Date()
        s.lighterWeekOf.append(SelfTrain.day(next))
        run(r, s, "Next week is a lighter week for \(r.name)")
    }
    private func swap(_ r: SelfRoutine, _ from: String, _ to: String) {
        guard var s = r.schedule else { return }
        let until = Calendar.training.date(byAdding: .day, value: 21, to: Date()) ?? Date()
        s.swaps.removeAll { $0.from == from }
        s.swaps.append(SelfSwap(from: from, to: to, until: SelfTrain.day(until)))
        run(r, s, "\(to) in for \(from) for 3 weeks")
    }
    private func slow(_ r: SelfRoutine, _ name: String) {
        guard var s = r.schedule else { return }
        s.ramps[name] = SelfRamp(kind: "weight", amount: 2.5)
        run(r, s, "\(name) now climbs 2.5 a week")
    }
}

// MARK: - SD10 · New goal

struct NewGoalSheet: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var st = SelfTrain.shared
    @Environment(\.dismiss) private var dismiss
    @State private var kind = "lift"
    @State private var lift = "Back Squat"
    @State private var target: Double = 0
    @State private var reps = 10
    @State private var sets = 3
    @State private var weight: Double = 0
    @State private var perWeek = 4
    @State private var weeks = 8
    @State private var by = Calendar.training.date(byAdding: .day, value: 84, to: Date()) ?? Date()
    @State private var saving = false
    @State private var pickingLift = false

    /// Their best est. 1RM on the lift, and the set it came from.
    private var best: (e1rm: Double, w: Double, r: Int)? {
        guard let top = store.history(for: lift).max(by: { $0.estimatedOneRepMax < $1.estimatedOneRepMax }),
              let set = top.sets.max(by: { ProgressEngine.oneRepMax(weight: $0.weight, reps: $0.reps) < ProgressEngine.oneRepMax(weight: $1.weight, reps: $1.reps) }) else { return nil }
        return (top.estimatedOneRepMax, set.weight, set.reps)
    }
    private var bodyWeight: Double? { store.checkIns.sorted { $0.date < $1.date }.compactMap { GoalMath.bodyWeight($0) }.last }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("New goal").font(BrandFont.display(30)).foregroundColor(Brand.text)
                type("lift", "Lift a weight", "Squat 315")
                type("reps", "Reps at a weight", "Bench 3 × 10 at 185")
                type("bodyweight", "Body weight", "Get to 200 lb")
                type("showUp", "Show up", "4 workouts a week for 8 weeks")
                fields.card(padding: 14)
                Button { save() } label: { Label(saving ? "Saving…" : "Set goal", systemImage: "flag.fill") }
                    .buttonStyle(DSButtonStyle(kind: .primary))
                    .disabled(saving || !valid)
            }
            .padding(20).padding(.top, 10)
        }
        .sheetFitsScrollContent()
        .background(Brand.bg.ignoresSafeArea())
        .sheet(isPresented: $pickingLift) {
            AddExerciseSheet { name, _ in lift = name; prefill() }.environmentObject(store).presentationDragIndicator(.visible)
        }
        .onAppear(perform: prefill)
    }

    private var valid: Bool {
        switch kind {
        case "lift": return target > 0
        case "reps": return weight > 0 && reps > 0
        case "bodyweight": return target > 0
        default: return perWeek > 0
        }
    }

    private func type(_ k: String, _ t: String, _ s: String) -> some View {
        let on = kind == k
        return Button { withAnimation(.spring(response: 0.3)) { kind = k; prefill() } } label: {
            HStack(spacing: 12) {
                Image(systemName: on ? "flag.fill" : "plus").font(.system(size: 13, weight: .bold))
                    .foregroundColor(on ? Brand.onVolt : Brand.text)
                    .frame(width: 32, height: 32).background(Circle().fill(on ? Brand.volt : Brand.text.opacity(0.06)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(t).font(BrandFont.body(15, .heavy)).foregroundColor(Brand.text)
                    Text(s).font(BrandFont.body(12)).foregroundColor(Brand.mute)
                }
                Spacer()
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16).fill(Brand.card))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(on ? Brand.voltLine : Brand.line, lineWidth: on ? 2 : 1))
        }
        .buttonStyle(PressableStyle())
    }

    @ViewBuilder
    private var fields: some View {
        VStack(alignment: .leading, spacing: 12) {
            if kind == "lift" || kind == "reps" {
                Button { pickingLift = true } label: {
                    field("LIFT") { HStack { Text(lift).font(BrandFont.body(16, .heavy)).foregroundColor(Brand.text); Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).foregroundColor(Brand.mute) } }
                }
                .buttonStyle(.plain)
            }
            HStack(alignment: .top, spacing: 10) {
                switch kind {
                case "lift":
                    field("TARGET (\(StatsUnits.weightLabel))") { number($target) }
                case "reps":
                    field("SETS × REPS") { HStack(spacing: 4) { Stepper("\(sets) × \(reps)", value: $reps, in: 1...30).labelsHidden(); Text("\(sets) × \(reps)").font(BrandFont.body(16, .heavy)).foregroundColor(Brand.text) } }
                    field("AT (\(StatsUnits.weightLabel))") { number($weight) }
                case "bodyweight":
                    field("TARGET (\(StatsUnits.weightLabel))") { number($target) }
                default:
                    field("A WEEK") { Stepper("\(perWeek)", value: $perWeek, in: 1...7).font(BrandFont.body(16, .heavy)) }
                    field("FOR") { Stepper("\(weeks) wks", value: $weeks, in: 2...26).font(BrandFont.body(16, .heavy)) }
                }
                if kind != "showUp" {
                    field("BY") {
                        DatePicker("", selection: $by, in: Date().addingTimeInterval(7 * 86400)..., displayedComponents: .date).labelsHidden()
                    }
                }
            }
            Text(hint).font(BrandFont.body(12)).foregroundColor(Brand.mute).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func field<V: View>(_ label: String, @ViewBuilder _ v: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(BrandFont.body(11, .heavy)).foregroundColor(Brand.mute)
            v()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func number(_ b: Binding<Double>) -> some View {
        TextField("0", value: Binding(get: { StatsUnits.weight(b.wrappedValue) }, set: { b.wrappedValue = StatsUnits.isKg ? $0 / 0.45359237 : $0 }),
                  format: .number.precision(.fractionLength(0...1)))
            .keyboardType(.decimalPad).font(BrandFont.body(16, .heavy)).foregroundColor(Brand.text)
    }

    /// "Best now: 275 (est. 1RM from 255 × 5). That's about +4 lb a week."
    private var hint: String {
        let weeksLeft = max(1, by.timeIntervalSince(Date()) / (7 * 86400))
        switch kind {
        case "lift":
            guard let b = best else { return "No \(lift) logged yet. Your first session sets the starting point." }
            let per = max(0, target - b.e1rm) / weeksLeft
            return "Best now: \(GoalMath.w(b.e1rm)) (est. 1RM from \(GoalMath.w(b.w)) × \(b.r)). That’s about +\(GoalMath.w(per)) \(StatsUnits.weightLabel) a week."
        case "reps":
            return "Counts the \(sets) best sets at \(GoalMath.w(weight)) or more in a session."
        case "bodyweight":
            guard let bw = bodyWeight else { return "Comes from the body weight in your check-ins." }
            let per = abs(target - bw) / weeksLeft
            return "Now: \(GoalMath.w(bw)) from your last check-in. That’s about \(GoalMath.w(per)) \(StatsUnits.weightLabel) a week."
        default:
            return "A week counts when you finish \(perWeek) workouts in it (Monday to Sunday)."
        }
    }

    private func prefill() {
        switch kind {
        case "lift":
            if let b = best { target = ((b.e1rm * 1.12) / 5).rounded() * 5 } else { target = 0 }
        case "reps":
            if let last = store.history(for: lift).last, let top = last.sets.max(by: { $0.weight < $1.weight }) {
                weight = top.weight; sets = max(1, last.sets.filter { $0.weight >= top.weight }.count); reps = top.reps + 2
            }
        case "bodyweight":
            if let bw = bodyWeight { target = (bw - 10).rounded() }
        default: break
        }
    }

    private func save() {
        saving = true
        let today = SelfTrain.day(Date())
        var d: GoalDoc
        switch kind {
        case "lift":
            d = GoalDoc(kind: "lift", exercise: lift, target: target, by: SelfTrain.day(by), start: best?.e1rm, startDate: today)
        case "reps":
            let s = GoalMath.series(GoalDoc(kind: "reps", exercise: lift, target: Double(reps), weight: weight, sets: sets, by: SelfTrain.day(by), start: nil, startDate: today), store: store)
            d = GoalDoc(kind: "reps", exercise: lift, target: Double(reps), weight: weight, sets: sets, by: SelfTrain.day(by),
                        start: s.last?.1 ?? 0, startDate: today)
        case "bodyweight":
            d = GoalDoc(kind: "bodyweight", target: target, by: SelfTrain.day(by), start: bodyWeight, startDate: today)
        default:
            let end = Calendar.training.date(byAdding: .day, value: 7 * weeks, to: Date()) ?? Date()
            d = GoalDoc(kind: "showUp", target: Double(perWeek), weeks: weeks, by: SelfTrain.day(end), start: 0, startDate: today)
        }
        Task {
            if let g = await st.addGoal(d) {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                st.openGoalId = g.id
                if store.activeTab != .goals { store.select(.goals) }
                dismiss()
            }
            saving = false
        }
    }
}

// MARK: - SD11 · Home ▸ From your stats: the goal card (first in line)

struct GoalStatsCard: View {
    @EnvironmentObject var store: AppStore
    let goal: SelfGoal

    var body: some View {
        let p = GoalMath.progress(goal, store: store)
        let d = goal.doc
        Button { SelfTrain.shared.openGoalId = goal.id; store.select(.goals) } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "flag.fill").font(.system(size: 11, weight: .bold)).foregroundColor(Brand.onVolt)
                        .frame(width: 26, height: 26).background(Circle().fill(Brand.volt))
                    Text("YOUR GOAL").font(BrandFont.body(10, .bold)).tracking(1.2).headerPill()
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundColor(Brand.mute)
                }
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(GoalMath.valueText(d, p.current)) → \(GoalMath.valueText(d, d.target))").font(BrandFont.display(32)).foregroundColor(Brand.text)
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Text("\(d.exercise == nil ? GoalMath.title(d) : GoalMath.short(d.exercise ?? "")) · by \(GoalMath.byText(d, long: false))")
                        .font(BrandFont.body(12, .semibold)).foregroundColor(Brand.mute).lineLimit(1)
                }
                DSProgressBar(fraction: p.fraction)
                Text(sentence(d, p)).font(BrandFont.body(13)).foregroundColor(Brand.text.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
            }
            .card(padding: 16)
        }
        .buttonStyle(PressableStyle())
    }

    private func sentence(_ d: GoalDoc, _ p: GoalMath.Progress) -> String {
        if p.fraction >= 1 { return "You got there. Set the next one in Goals." }
        var t = "\(GoalMath.toGoText(d, p))."
        if let r = p.perWeek, d.kind == "lift" || d.kind == "bodyweight" {
            t += " At about \(r >= 0 ? "+" : "−")\(GoalMath.w(abs(r))) \(StatsUnits.weightLabel) a week"
            if let pr = p.projected { t += " you get there around \(pr.formatted(.dateTime.month(.wide).day()))" }
            t += ": \(p.odds.rawValue.lowercased())."
        } else {
            t += " \(p.odds.rawValue)."
        }
        return t
    }
}

// MARK: - SD12 · Stats ▸ Insights: the goal is the first card

struct GoalInsightCard: View {
    @EnvironmentObject var store: AppStore
    let goal: SelfGoal

    var body: some View {
        let p = GoalMath.progress(goal, store: store)
        let d = goal.doc
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "flag.fill").font(.system(size: 11, weight: .bold)).foregroundColor(Brand.onVolt)
                    .frame(width: 22, height: 22).background(Circle().fill(Brand.volt))
                Text("YOUR GOAL").font(BrandFont.body(10, .bold)).tracking(1.2).foregroundColor(Brand.voltText)
                Spacer()
                GoalOddsTag(odds: p.odds)
            }
            Text("\(GoalMath.valueText(d, p.current)) → \(GoalMath.valueText(d, d.target))").font(BrandFont.display(28)).foregroundColor(Brand.text)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(line(d, p)).font(BrandFont.body(12)).foregroundColor(Brand.text.opacity(0.85)).lineLimit(3)
            GoalChart(doc: d, p: p, height: 170)
        }
        .padding(14)
        .frame(height: 330, alignment: .top)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.black).clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Brand.voltLine.opacity(0.6), lineWidth: 1))
    }

    private func line(_ d: GoalDoc, _ p: GoalMath.Progress) -> String {
        let label = d.exercise.map { "\(GoalMath.short($0)) \(d.kind == "lift" ? "est. 1RM" : "reps")" } ?? GoalMath.title(d)
        var t = "\(label), \(p.current >= p.start ? "up" : "down") \(d.kind == "reps" ? "\(Int(abs(p.current - p.start)))" : GoalMath.w(abs(p.current - p.start)) + " " + StatsUnits.weightLabel) since \((SelfTrain.date(d.startDate) ?? Date()).formatted(.dateTime.month(.abbreviated).day()))."
        if let pr = p.projected { t += " At this pace: \(GoalMath.valueText(d, d.target)) by about \(pr.formatted(.dateTime.month(.abbreviated).day()))." }
        return t
    }
}

// MARK: - SD15 · Awards: a group per goal (first among the groups)

struct GoalAwardsGroup: View {
    @EnvironmentObject var store: AppStore
    let goal: SelfGoal

    var body: some View {
        let ms = GoalMath.milestones(goal)
        let hit = Set(goal.doc.milestonesHit)
        VStack(alignment: .leading, spacing: 10) {
            DSSectionHeader(title: GoalMath.titleBy(goal.doc).uppercased(), subtitle: "\(hit.count) of \(ms.count)")
            Button { SelfTrain.shared.openGoalId = goal.id; store.select(.goals) } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        ForEach(Array(ms.enumerated()), id: \.offset) { i, v in
                            VStack(spacing: 4) {
                                ZStack {
                                    if hit.contains(i + 1) {
                                        Circle().fill(Brand.volt)
                                        Image(systemName: i == ms.count - 1 ? "star.fill" : "flag.fill").font(.system(size: 13, weight: .bold)).foregroundColor(Brand.onVolt)
                                    } else {
                                        Circle().strokeBorder(SelfStyle.dash, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                                    }
                                }
                                .frame(width: 34, height: 34)
                                Text(GoalMath.valueText(goal.doc, v)).font(BrandFont.body(11, .heavy)).foregroundColor(Brand.text)
                                    .lineLimit(1).minimumScaleFactor(0.6)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    Text("Each step toward your goal is an award, with the full celebration.")
                        .font(BrandFont.body(12)).foregroundColor(Brand.mute)
                }
                .card(padding: 14)
            }
            .buttonStyle(PressableStyle())
        }
    }
}

// MARK: - GL7 · The checkpoint on that lift's card during the workout

struct GoalCheckpointStrip: View {
    @EnvironmentObject var store: AppStore
    let exercise: Exercise

    var body: some View {
        if let gc = SelfTrain.shared.checkpoint(for: exercise.name) {
            let g = gc.0, c = gc.1
            let hit = g.doc.checkpointsHit.contains(c.index)
            HStack(spacing: 10) {
                Image(systemName: hit ? "checkmark" : "flag.fill").font(.system(size: 12, weight: .bold)).foregroundColor(Brand.onVolt)
                    .frame(width: 28, height: 28).background(Circle().fill(Brand.volt))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Checkpoint: \(c.text)\(hit ? " ✓" : "")").font(BrandFont.body(13, .heavy)).foregroundColor(.white)
                    Text(hit ? "Hit this week. \(GoalMath.title(g.doc)) is on track." : "Hit it and you’re on track for \(GoalMath.title(g.doc))")
                        .font(BrandFont.body(11)).foregroundColor(.white.opacity(0.65))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 14).fill(GoalStyle.ink))
        }
    }
}

extension SelfTrain {
    /// This week's checkpoint for a lift, if a goal is on it.
    func checkpoint(for exercise: String) -> (SelfGoal, GoalMath.Checkpoint)? {
        guard on, let g = activeGoals.first(where: { $0.doc.exercise == exercise && $0.reachedAt == nil && ($0.doc.kind == "lift" || $0.doc.kind == "reps") }) else { return nil }
        let p = GoalMath.progress(g, store: AppStore.shared)
        guard let c = GoalMath.checkpoints(g, store: AppStore.shared).first(where: { $0.index == p.checkpointNow }) else { return nil }
        return (g, c)
    }

    /// A set was just logged: did it hit this week's checkpoint? (The quick celebration, mid-workout.)
    func setLogged(exercise: String, reps: Int, weight: Double) {
        guard let gc = checkpoint(for: exercise), !gc.0.doc.checkpointsHit.contains(gc.1.index) else { return }
        let g = gc.0, c = gc.1
        let value: Double = g.doc.kind == "lift" ? ProgressEngine.oneRepMax(weight: weight, reps: reps)
            : (weight >= (g.doc.weight ?? 0) - 0.01 ? Double(reps) : 0)
        guard GoalMath.reached(g, value: value, at: c.value) else { return }
        var doc = g.doc
        doc.checkpointsHit.append(c.index)
        updateGoal(g.id, doc: doc)
        inWorkoutMoment = .checkpoint(goalId: g.id, index: c.index, of: GoalMath.checkpointCount(g.doc), text: c.text)
    }
}
