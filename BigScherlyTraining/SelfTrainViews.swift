import SwiftUI
import UIKit

// MARK: - Train on your own: screens (Dec 11, 2026)
// Mockups SD1–SD7, SD11, SD13, SD14 on the design canvas. Data and maths: SelfTrain.swift.

enum SelfStyle {
    static let ink = Color(hex: 0x111113)
    static let dash = Color(hex: 0x8E8E93)
}

/// A rounded card outline in the dashed grey (things that will land here).
struct SelfGhostCard<Content: View>: View {
    var minHeight: CGFloat = 0
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 6) { content() }
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
            .padding(16)
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(SelfStyle.dash, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
    }
}

/// The stylized round + in your accent.
struct SelfPlusCircle: View {
    var size: CGFloat = 28
    var fill: Color = Brand.volt
    var ink: Color = Brand.onVolt
    var body: some View {
        Image(systemName: "plus").font(.system(size: size * 0.46, weight: .heavy)).foregroundColor(ink)
            .frame(width: size, height: size).background(Circle().fill(fill))
    }
}

// MARK: - SD1 · Setup: three taps (entrance reworked Dec 11, 2026 — mockups SI1–SI3)
// Home lands first. A beat later the dark invite card springs up from the bottom (SI1); Let's go
// grows that same card into the full setup (SI2), and the questions arrive one by one (SI3).
// From Settings ▸ Training setup it rises straight to the full setup.

/// Lives in MainShell over everything, so Home is visible underneath while the invite is up.
struct SelfSetupEntrance: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var st = SelfTrain.shared
    @State private var phase = 0            // 0 hidden · 1 invite · 2 full setup
    @State private var pending: DispatchWorkItem?

    private var eligible: Bool { st.showSetup && store.sessionWorkoutId == nil && store.awardToCelebrate == nil }
    private static let grow = Animation.spring(response: 0.55, dampingFraction: 0.86)

    var body: some View {
        ZStack(alignment: .bottom) {
            if phase > 0 {
                Color.black.opacity(phase == 2 ? 0.55 : 0.32)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {}                       // Home stays put underneath
                    .transition(.opacity)
                SelfSetupView(expanded: phase == 2,
                              onLetsGo: { withAnimation(Self.grow) { phase = 2 } },
                              onClose: close)
                    .frame(maxWidth: .infinity, maxHeight: phase == 2 ? .infinity : nil)
                    .clipShape(RoundedRectangle(cornerRadius: phase == 2 ? 0 : 30, style: .continuous))
                    .shadow(color: .black.opacity(phase == 2 ? 0 : 0.35), radius: 24, y: -6)
                    .padding(.horizontal, phase == 2 ? 0 : 14)
                    .padding(.bottom, phase == 2 ? 0 : 24)
                    .ignoresSafeArea(edges: phase == 2 ? .all : [])
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .onAppear { schedule() }
        .onChange(of: eligible) { _, _ in schedule() }
    }

    /// Home lands first: the invite comes up about a second after it's showing.
    private func schedule() {
        pending?.cancel()
        if !st.showSetup, phase > 0 { close(); return }
        guard eligible, phase == 0 else { return }
        let direct = st.setupDirect
        let w = DispatchWorkItem {
            guard st.showSetup, store.sessionWorkoutId == nil, store.awardToCelebrate == nil else { return }
            withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) { phase = direct ? 2 : 1 }
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + (direct ? 0.05 : 1.1), execute: w)
    }

    private func close() {
        pending?.cancel()
        withAnimation(.spring(response: 0.45, dampingFraction: 0.9)) { phase = 0 }
        st.showSetup = false
        st.setupDirect = false
    }
}

struct SelfSetupView: View {
    @ObservedObject private var st = SelfTrain.shared
    @EnvironmentObject var store: AppStore
    var expanded = true
    var onLetsGo: () -> Void = {}
    var onClose: () -> Void = {}
    @State private var goal = "strength"
    @State private var days = 4
    @State private var level = "oneToThree"
    @State private var saving = false
    @State private var answered: Set<Int> = []
    @State private var scrollTo: String?
    @Namespace private var ns

    private var firstName: String { store.client.name.split(separator: " ").first.map(String.init) ?? "" }

    var body: some View {
        Group {
            if expanded {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            hero
                            questions
                        }
                    }
                    .onChange(of: scrollTo) { _, id in
                        guard let id else { return }
                        withAnimation(.easeInOut(duration: 0.55)) { proxy.scrollTo(id, anchor: .top) }
                        scrollTo = nil
                    }
                }
                .background(Brand.bg)
            } else {
                hero
            }
        }
        .onAppear {
            if let s = st.setup { goal = s.goal; days = s.daysPerWeek; level = s.experience }
        }
    }

    // The questions: each block rises and fades in, a little after the one before (SI3).
    private var questions: some View {
        VStack(alignment: .leading, spacing: 14) {
            question(1, "What are you training for?").id("q1").staggeredAppear(1)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(Array(SelfSetup.goals.prefix(4).enumerated()), id: \.offset) { i, g in
                    goalTile(g.id, g.title, g.sub, g.icon).staggeredAppear(2 + i)
                }
            }
            if let sport = SelfSetup.goals.last { sportRow(sport.id, sport.title, sport.sub, sport.icon).staggeredAppear(6) }

            question(2, "How many days a week?").padding(.top, 10).id("q2").staggeredAppear(7)
            HStack(spacing: 8) {
                ForEach([2, 3, 4, 5, 6], id: \.self) { n in dayButton(n) }
            }
            .staggeredAppear(8)
            weekPreview.staggeredAppear(9)

            question(3, "How long have you been lifting?").padding(.top, 10).id("q3").staggeredAppear(10)
            VStack(spacing: 10) {
                ForEach(SelfSetup.levels, id: \.id) { l in levelRow(l.id, l.title, l.sub, l.bars) }
            }
            .staggeredAppear(11)

            VStack(spacing: 12) {
                Button {
                    saving = true
                    Task {
                        await st.saveSetup(SelfSetup(goal: goal, daysPerWeek: days, experience: level))
                        saving = false
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        onClose()
                    }
                } label: {
                    HStack(spacing: 10) {
                        Text(saving ? "Building…" : "Build my Home").font(BrandFont.body(16, .heavy))
                        Image(systemName: "chevron.right").font(.system(size: 14, weight: .heavy))
                    }
                    .foregroundColor(Brand.onVolt)
                    .frame(maxWidth: .infinity).frame(height: 56)
                    .background(Capsule().fill(Brand.volt))
                    .shadow(color: Brand.volt.opacity(0.4), radius: 14, y: 8)
                }
                .buttonStyle(PressableStyle())
                .disabled(saving)
                Button("Skip for now") { onClose() }
                    .font(BrandFont.body(13, .semibold)).foregroundColor(Brand.mute)
            }
            .padding(.top, 14)
            .id("build")
            .staggeredAppear(12)
        }
        .padding(.horizontal, 20).padding(.top, 30).padding(.bottom, 40)
    }

    /// A question was answered: its dash lights up, and the page glides to the next one.
    private func answer(_ n: Int) {
        let first = !answered.contains(n)
        withAnimation(.spring(response: 0.35)) { _ = answered.insert(n) }
        UISelectionFeedbackGenerator().selectionChanged()
        guard first else { return }
        let next = n == 3 ? "build" : "q\(n + 1)"
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { scrollTo = next }
    }

    /// The dark card: the invite (SI1) and, grown, the setup's header (SI2–SI3). Same headline both ways.
    private var hero: some View {
        VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Rectangle().fill(Brand.volt).frame(width: 26, height: 3)
                    Text(firstName.isEmpty ? "WELCOME TO BIG SCHERLY" : "WELCOME, \(firstName.uppercased())")
                        .font(BrandFont.body(12, .heavy)).tracking(1.2).foregroundColor(.white)
                }
                .matchedGeometryEffect(id: "eyebrow", in: ns)
                Text("Let’s set\nyou up").font(BrandFont.display(expanded ? 50 : 46)).foregroundColor(.white).lineSpacing(-6)
                    .matchedGeometryEffect(id: "title", in: ns)
                Text(expanded ? "Three taps. Change any of it later in Settings."
                              : "Three taps and Home builds itself around you: your days, your starters, your pace.")
                    .font(BrandFont.body(13)).foregroundColor(.white.opacity(0.72))
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { i in
                        Capsule().fill(i == 0 || answered.contains(i + 1) ? Brand.volt : Color.white.opacity(0.25))
                            .frame(width: expanded ? 36 : 28, height: 5)
                    }
                }
                .padding(.top, 6)
                if !expanded {
                    Button(action: onLetsGo) {
                        HStack(spacing: 8) {
                            Text("Let’s go").font(BrandFont.body(16, .heavy))
                            Image(systemName: "chevron.right").font(.system(size: 14, weight: .heavy))
                        }
                        .foregroundColor(Brand.onVolt)
                        .frame(maxWidth: .infinity).frame(height: 54)
                        .background(Capsule().fill(Brand.volt))
                        .shadow(color: Brand.volt.opacity(0.35), radius: 12, y: 8)
                    }
                    .buttonStyle(PressableStyle())
                    .padding(.top, 10)
                    .transition(.opacity)
                    Button("Later") { onClose() }
                        .font(BrandFont.body(13, .semibold)).foregroundColor(.white.opacity(0.6))
                        .frame(maxWidth: .infinity)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, expanded ? 74 : 22)
            .padding(.bottom, expanded ? 26 : 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        // The dark card and its glow sit behind the words, so the card is only as tall as they are.
        .background(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                SelfStyle.ink
                Circle().fill(Brand.volt).frame(width: 260, height: 260).blur(radius: 80).opacity(0.5)
                    .offset(x: 200, y: -80)
                Circle().fill(Brand.volt).frame(width: 200, height: 200).blur(radius: 90).opacity(0.22)
                    .offset(x: -90, y: 120)
            }
        }
        .clipped()
    }

    private func question(_ n: Int, _ t: String) -> some View {
        HStack(spacing: 10) {
            Text("\(n)").font(BrandFont.body(12, .heavy)).foregroundColor(.white)
                .frame(width: 26, height: 26).background(Circle().fill(SelfStyle.ink))
                .overlay(Circle().stroke(Brand.line, lineWidth: 1))
            Text(t).font(BrandFont.body(19, .heavy)).foregroundColor(Brand.text)
        }
    }

    private func goalTile(_ id: String, _ t: String, _ sub: String, _ icon: String) -> some View {
        let on = goal == id
        return Button { withAnimation(.spring(response: 0.3)) { goal = id }; answer(1) } label: {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: icon).font(.system(size: 15, weight: .bold))
                    .foregroundColor(on ? Brand.onVolt : Brand.text)
                    .frame(width: 36, height: 36).background(Circle().fill(on ? Brand.volt : Brand.text.opacity(0.06)))
                Text(t).font(BrandFont.body(15, .heavy)).foregroundColor(Brand.text)
                Text(sub).font(BrandFont.body(11)).foregroundColor(Brand.mute).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 18).fill(Brand.card))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(on ? Brand.voltLine : Brand.line, lineWidth: on ? 2 : 1))
            .overlay(alignment: .topTrailing) {
                if on {
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundColor(Brand.onVolt)
                        .frame(width: 20, height: 20).background(Circle().fill(Brand.volt)).padding(10)
                }
            }
            .shadow(color: on ? Brand.volt.opacity(0.25) : .clear, radius: 10, y: 6)
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func sportRow(_ id: String, _ t: String, _ sub: String, _ icon: String) -> some View {
        let on = goal == id
        return Button { withAnimation(.spring(response: 0.3)) { goal = id }; answer(1) } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 15, weight: .bold))
                    .foregroundColor(on ? Brand.onVolt : Brand.text)
                    .frame(width: 36, height: 36).background(Circle().fill(on ? Brand.volt : Brand.text.opacity(0.06)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(t).font(BrandFont.body(15, .heavy)).foregroundColor(Brand.text)
                    Text(sub).font(BrandFont.body(11)).foregroundColor(Brand.mute)
                }
                Spacer()
                if on {
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundColor(Brand.onVolt)
                        .frame(width: 20, height: 20).background(Circle().fill(Brand.volt))
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 18).fill(Brand.card))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(on ? Brand.voltLine : Brand.line, lineWidth: on ? 2 : 1))
        }
        .buttonStyle(PressableStyle())
    }

    private func dayButton(_ n: Int) -> some View {
        let on = days == n
        return Button { withAnimation(.spring(response: 0.3)) { days = n }; answer(2) } label: {
            Text("\(n)").font(BrandFont.display(28)).foregroundColor(on ? Brand.onVolt : Brand.text)
                .frame(maxWidth: .infinity).frame(height: 54)
                .background(RoundedRectangle(cornerRadius: 16).fill(on ? Brand.volt : Brand.card))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(on ? Color.clear : Brand.line, lineWidth: 1))
                .shadow(color: on ? Brand.volt.opacity(0.33) : .clear, radius: 8, y: 6)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("\(n) days a week")
    }

    private var weekPreview: some View {
        let planned = SelfTrain.plannedWeekdays(days)
        return VStack(spacing: 8) {
            HStack {
                ForEach(1...7, id: \.self) { d in
                    VStack(spacing: 4) {
                        Text(Calendar.trainingWeekdayLetters[d - 1]).font(BrandFont.body(10, .heavy)).foregroundColor(Brand.mute)
                        Circle().strokeBorder(SelfStyle.dash, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                            .frame(width: 26, height: 26).opacity(planned.contains(d) ? 1 : 0)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            Text("Your \(days) days on Home. Move them any time.").font(BrandFont.body(11)).foregroundColor(Brand.mute)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(Brand.card))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Brand.line, lineWidth: 1))
        .animation(.spring(response: 0.3), value: days)
    }

    private func levelRow(_ id: String, _ t: String, _ sub: String, _ bars: Int) -> some View {
        let on = level == id
        return Button { withAnimation(.spring(response: 0.3)) { level = id }; answer(3) } label: {
            HStack(spacing: 12) {
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(0..<4, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(i < bars ? (on ? Brand.voltLine : Brand.text) : Brand.text.opacity(0.15))
                            .frame(width: 6, height: CGFloat(8 + i * 5))
                    }
                }
                .frame(height: 24, alignment: .bottom)
                VStack(alignment: .leading, spacing: 2) {
                    Text(t).font(BrandFont.body(14, .heavy)).foregroundColor(Brand.text)
                    Text(sub).font(BrandFont.body(11)).foregroundColor(Brand.mute)
                }
                Spacer()
                ZStack {
                    Circle().stroke(on ? Color.clear : Brand.line, lineWidth: 1.5)
                    if on {
                        Circle().fill(Brand.volt)
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundColor(Brand.onVolt)
                    }
                }
                .frame(width: 22, height: 22)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 16).fill(Brand.card))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(on ? Brand.voltLine : Brand.line, lineWidth: on ? 2 : 1))
        }
        .buttonStyle(PressableStyle())
    }
}

// MARK: - Home: the hero (SD2 Start Workout · SD11 Up next · SD14 missed day)

struct SelfHomeHero: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var st = SelfTrain.shared
    @State private var showStart = false

    private let cal = Calendar.training

    var body: some View {
        Group {
            if let m = st.missed {
                missedCard(m)
            } else if let w = todays {
                upNext(w)
            } else {
                startCard
            }
        }
        .sheet(isPresented: $showStart) {
            StartWorkoutSheet().environmentObject(store).presentationDragIndicator(.visible)
        }
    }

    /// Today's planned workout from a routine, not yet done.
    private var todays: Workout? {
        store.workouts.filter { !$0.completed && $0.skipped != true && cal.isDateInToday($0.date) }
            .sorted { $0.date < $1.date }.first
    }
    private var nextPlanned: Workout? {
        let today = cal.startOfDay(for: Date())
        return store.workouts.filter { !$0.completed && $0.skipped != true && $0.date >= today }.sorted { $0.date < $1.date }.first
    }

    private var startCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("READY WHEN YOU ARE").font(BrandFont.body(11, .heavy)).tracking(1.4).foregroundColor(Brand.text)
            Text("Start Workout").font(BrandFont.display(40)).foregroundColor(Brand.text)
            Group {
                if let n = nextPlanned {
                    Text("Next up: \(n.title), \(n.date.formatted(.dateTime.weekday(.wide))). Or train now.")
                } else {
                    Text("Pick a starter or build your own as you go.")
                }
            }
            .font(BrandFont.body(13)).foregroundColor(Brand.mute)
            Button { showStart = true } label: { Label("Start Workout", systemImage: "play.fill") }
                .buttonStyle(DSButtonStyle(kind: .primary))
                .tourTarget("home.start")
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 22).fill(Brand.card))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Brand.voltLine, lineWidth: 2))
    }

    private func upNext(_ w: Workout) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("UP NEXT · TODAY").font(BrandFont.body(11, .heavy)).tracking(1.4).foregroundColor(Brand.text)
            Text(title(w)).font(BrandFont.display(36)).foregroundColor(Brand.text).lineLimit(2).minimumScaleFactor(0.7)
            Text(line(w)).font(BrandFont.body(13)).foregroundColor(Brand.mute).lineLimit(2)
            HStack(spacing: 8) {
                Button { store.openSession(w.id) } label: { Label("Start", systemImage: "play.fill") }
                    .buttonStyle(DSButtonStyle(kind: .primary))
                    .frame(maxWidth: .infinity)
                    .layoutPriority(2)
                Button("Other") { showStart = true }
                    .buttonStyle(DSButtonStyle(kind: .secondary))
                    .frame(width: 110)
            }
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 22).fill(Brand.card))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Brand.line, lineWidth: 1))
    }

    /// "Leg Day · Week 1"
    private func title(_ w: Workout) -> String {
        guard let r = st.routine(for: w.id), let s = r.schedule, let start = SelfTrain.date(s.start) else { return w.title }
        let wk = (cal.dateComponents([.day], from: cal.trainingWeekStart(start), to: w.date).day ?? 0) / 7 + 1
        return "\(w.title) · Week \(wk)"
    }

    /// "Squat 3×5 @ 245 (+5) · RDL · Split squat · Calves"
    private func line(_ w: Workout) -> String {
        guard let first = w.exercises.first else { return "Add exercises as you go" }
        let plan = SetTarget.summary(first)
        let rest = w.exercises.dropFirst().map { $0.name }
        return ([GoalMath.short(first.name) + " " + plan] + rest).joined(separator: " · ")
    }

    private func missedCard(_ w: Workout) -> some View {
        let when = cal.isDateInYesterday(w.date) ? "yesterday" : w.date.formatted(.dateTime.weekday(.wide))
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "clock.arrow.circlepath").font(.system(size: 14, weight: .bold)).foregroundColor(Brand.text)
                    .frame(width: 32, height: 32).background(Circle().fill(Brand.text.opacity(0.06)))
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(w.title) was \(when)").font(BrandFont.body(15, .heavy)).foregroundColor(Brand.text)
                    Text("No problem. Pick how to catch up:").font(BrandFont.body(12)).foregroundColor(Brand.mute)
                }
            }
            Button {
                WorkoutActions.shared.move(w.id, to: Date())
                store.openSession(w.id)
            } label: { Label("Do it today", systemImage: "play.fill") }
                .buttonStyle(DSButtonStyle(kind: .primary))
            Button("Shift the rest of the week a day") { st.shiftWeek(from: w) }
                .buttonStyle(DSButtonStyle(kind: .secondary))
            Button("Skip it") { WorkoutActions.shared.skip(w.id) }
                .font(BrandFont.body(13, .semibold)).foregroundColor(Brand.mute)
                .frame(maxWidth: .infinity)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 22).fill(Brand.card))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Brand.voltLine, lineWidth: 2))
    }
}

// MARK: - Home: My routines

struct SelfRoutinesSection: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var st = SelfTrain.shared
    @State private var open: SelfRoutine?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            DSSectionHeader(title: "MY ROUTINES")
            if st.routines.isEmpty {
                SelfGhostCard {
                    Text("Your routines land here").font(BrandFont.body(14, .heavy)).foregroundColor(Brand.text)
                    Text("Finish a workout and save it as a routine: it becomes a one-tap start, and you can schedule it out.")
                        .font(BrandFont.body(12)).foregroundColor(Brand.mute).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(st.routines) { r in
                            Button { open = r } label: { tile(r) }.buttonStyle(PressableStyle())
                        }
                    }
                }
                .scrollClipDisabled()
            }
        }
        .sheet(item: $open) { r in RoutineSheet(routineId: r.id).environmentObject(store).presentationDragIndicator(.visible) }
    }

    private func tile(_ r: SelfRoutine) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(r.name).font(BrandFont.body(14, .heavy)).foregroundColor(Brand.text).lineLimit(1)
            Text(Self.when(r)).font(BrandFont.body(11)).foregroundColor(Brand.mute).lineLimit(1)
        }
        .frame(width: 168, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(Brand.card))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Brand.line, lineWidth: 1))
    }

    /// "Mon · Thu · week 1 of 6"
    static func when(_ r: SelfRoutine) -> String {
        guard let s = r.schedule, let start = SelfTrain.date(s.start) else { return "\(r.exercises.count) exercises · not scheduled" }
        let names = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        let days = s.days.sorted().map { names[max(0, min(6, $0 - 1))] }.joined(separator: " · ")
        let cal = Calendar.training
        let wk = (cal.dateComponents([.day], from: cal.trainingWeekStart(start), to: Date()).day ?? 0) / 7 + 1
        if wk < 1 { return "\(days) · starts \(start.formatted(.dateTime.month(.abbreviated).day()))" }
        if wk > s.weeks { return "\(days) · finished" }
        return "\(days) · week \(wk) of \(s.weeks)"
    }
}

/// One routine: start it now, schedule it, see the plan, rename or delete.
struct RoutineSheet: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var st = SelfTrain.shared
    @Environment(\.dismiss) private var dismiss
    let routineId: String
    @State private var scheduling = false
    @State private var confirmDelete = false
    @State private var showPlan = false

    private var r: SelfRoutine? { st.routines.first { $0.id == routineId } }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let r {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(r.name).font(BrandFont.display(32)).foregroundColor(Brand.text)
                        Text("\(r.exercises.count) exercises · \(r.setCount) sets · about \(r.minutes) min · \(SelfRoutinesSection.when(r))")
                            .font(BrandFont.body(12)).foregroundColor(Brand.mute)
                        VStack(spacing: 0) {
                            ForEach(r.exercises) { e in
                                HStack {
                                    Text(e.name).font(BrandFont.body(14, .bold)).foregroundColor(Brand.text)
                                    Spacer()
                                    Text(setsText(e)).font(BrandFont.body(12, .semibold)).foregroundColor(Brand.mute)
                                }
                                .padding(.vertical, 10)
                                Rectangle().fill(Brand.line).frame(height: 1)
                            }
                        }
                        .card(padding: 14)
                        Button {
                            let exs = r.exercises
                            Task {
                                if let id = await st.start(title: r.name, exercises: exs, routineId: r.id, open: false) {
                                    dismiss()
                                    st.openAfterSheet(id)
                                }
                            }
                        } label: { Label(st.busy ? "Starting…" : "Start it now", systemImage: "play.fill") }
                            .buttonStyle(DSButtonStyle(kind: .primary))
                        Button { scheduling = true } label: {
                            Label(r.schedule == nil ? "Schedule it" : "Change the schedule", systemImage: "calendar")
                        }
                        .buttonStyle(DSButtonStyle(kind: .secondary))
                        if r.schedule != nil {
                            Button { showPlan = true } label: { Label("See the plan", systemImage: "calendar.day.timeline.left") }
                                .buttonStyle(DSButtonStyle(kind: .secondary))
                        }
                        Button("Delete routine", role: .destructive) { confirmDelete = true }
                            .font(BrandFont.body(13, .semibold)).frame(maxWidth: .infinity).padding(.top, 6)
                    }
                    .padding(20)
                }
            }
            .sheetFitsScrollContent()
            .background(Brand.bg.ignoresSafeArea())
            .navigationDestination(isPresented: $scheduling) {
                if let r { ScheduleRoutineView(routine: r) { dismiss() } }
            }
            .navigationDestination(isPresented: $showPlan) {
                if let r { RoutinePlanView(routine: r) }
            }
            .confirmationDialog("Delete \(r?.name ?? "this routine")?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete it and its planned workouts", role: .destructive) {
                    if let r { Task { await st.deleteRoutine(r); dismiss() } }
                }
            } message: {
                Text("Workouts you’ve already done stay in your history.")
            }
        }
        .tint(Brand.voltText)
    }

    private func setsText(_ e: SelfExerciseDraft) -> String {
        guard let f = e.sets.first else { return "" }
        let w = f.weight > 0 ? " @ \(SetTarget.weightText(f.weight, unit: false))" : ""
        return "\(e.sets.count) × \(f.reps)\(w)"
    }
}

// MARK: - Home: What's coming (things that unlock as they train)

struct SelfComingSection: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        let items = coming
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                DSSectionHeader(title: "WHAT’S COMING")
                ForEach(items, id: \.0) { t, s, i in
                    SelfGhostCard {
                        HStack(spacing: 10) {
                            Image(systemName: i).font(.system(size: 16, weight: .semibold)).foregroundColor(SelfStyle.dash)
                            Text(t).font(BrandFont.body(14, .heavy)).foregroundColor(Brand.text)
                        }
                        Text(s).font(BrandFont.body(12)).foregroundColor(Brand.mute)
                    }
                }
            }
        }
    }

    private var coming: [(String, String, String)] {
        var out: [(String, String, String)] = []
        let counts = Dictionary(grouping: store.workouts.filter { $0.completed }.flatMap { $0.exercises.map { $0.name } }, by: { $0 }).mapValues { $0.count }
        if !counts.values.contains(where: { $0 >= 2 }) {
            out.append(("Your strength chart", "Appears after 2 workouts with the same lift.", "chart.line.uptrend.xyaxis"))
        }
        if store.personalRecords.isEmpty {
            out.append(("Your PR board", "Log a bench, squat or deadlift to start it.", "trophy"))
        }
        return out
    }
}

// MARK: - New-block reminder (SD13)

struct SelfBlockNudgeCard: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var st = SelfTrain.shared
    let nudge: SelfTrain.BlockNudge
    @State private var newBlock: NewBlockDraft?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "bell.fill").font(.system(size: 13, weight: .bold)).foregroundColor(Brand.onVolt)
                    .frame(width: 32, height: 32).background(Circle().fill(Brand.volt))
                Text("\(nudge.weeks) weeks on \(nudge.routine.name)").font(BrandFont.body(15, .heavy)).foregroundColor(Brand.text)
            }
            Text("Time for a new block? Fresh exercises break plateaus, go easier on your joints and keep it interesting.")
                .font(BrandFont.body(13)).foregroundColor(Brand.mute).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("New block") { newBlock = NewBlockDraft(exercises: st.newBlockDraft(from: nudge.routine)) }
                    .buttonStyle(DSButtonStyle(kind: .primary))
                Button("2 more weeks") { Task { await st.extend(nudge.routine) } }
                    .buttonStyle(DSButtonStyle(kind: .secondary))
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20).fill(Brand.card))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Brand.voltLine, lineWidth: 2))
        .sheet(item: $newBlock) { d in
            NavigationStack {
                SaveRoutineView(name: nudge.routine.name + " · Block 2", exercises: d.exercises, note: "Copied from \(nudge.routine.name) with a few lifts swapped for similar ones from the library. Keep or change any.") {
                    newBlock = nil
                }
            }
            .environmentObject(store)
            .tint(Brand.voltText)
        }
    }

    struct NewBlockDraft: Identifiable { let id = UUID(); let exercises: [SelfExerciseDraft] }
}

// MARK: - SD3 · Start Workout sheet

struct StartWorkoutSheet: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var st = SelfTrain.shared
    @ObservedObject private var catalog = ExerciseCatalog.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Start Workout").font(BrandFont.display(32)).foregroundColor(Brand.text)
                Button { go(title: "Workout", exercises: []) } label: {
                    HStack(spacing: 12) {
                        SelfPlusCircle(size: 40, fill: Brand.onVolt, ink: Brand.volt)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Empty workout").font(BrandFont.body(16, .heavy)).foregroundColor(Brand.onVolt)
                            Text("Add exercises as you go").font(BrandFont.body(12)).foregroundColor(Brand.onVolt.opacity(0.75))
                        }
                        Spacer()
                    }
                    .padding(16)
                    .background(RoundedRectangle(cornerRadius: 20).fill(Brand.volt))
                }
                .buttonStyle(PressableStyle())

                if !st.routines.isEmpty {
                    DSSectionHeader(title: "MY ROUTINES").padding(.top, 6)
                    ForEach(st.routines) { r in
                        row(icon: "repeat", r.name, r.exercises.map { $0.name }.prefix(4).joined(separator: ", "), "\(r.exercises.count) lifts") {
                            go(title: r.name, exercises: r.exercises, routineId: r.id)
                        }
                    }
                }

                DSSectionHeader(title: "STARTERS", subtitle: st.setup?.pickedFor).padding(.top, 6)
                ForEach(SelfStarters.all(for: st.setup)) { s in
                    row(icon: "dumbbell.fill", s.name, s.blurb, s.liftCount) {
                        let day = SelfStarters.nextDay(s, store: store)
                        go(title: day.title, exercises: SelfStarters.drafts(day.lifts))
                    }
                }
                Text("A starter fills in the exercises and sets; weights you’ve lifted before come in with a suggestion, new ones are blank for you to fill. Change anything.")
                    .font(BrandFont.body(12)).foregroundColor(Brand.mute).fixedSize(horizontal: false, vertical: true)
            }
            .padding(20).padding(.top, 8)
        }
        .sheetFitsScrollContent()
        .background(Brand.bg.ignoresSafeArea())
        .overlay { if st.busy { ProgressView().tint(Brand.voltText) } }
        .task { if !catalog.loaded { await catalog.load() } }
    }

    private func row(icon: String, _ t: String, _ s: String, _ cnt: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 15, weight: .bold)).foregroundColor(Brand.text)
                    .frame(width: 40, height: 40).background(Circle().fill(Brand.text.opacity(0.06)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(t).font(BrandFont.body(15, .heavy)).foregroundColor(Brand.text)
                    Text(s).font(BrandFont.body(12)).foregroundColor(Brand.mute).lineLimit(1)
                }
                Spacer(minLength: 6)
                Text(cnt).font(BrandFont.body(12)).foregroundColor(Brand.mute)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundColor(SelfStyle.dash)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 16).fill(Brand.card))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Brand.line, lineWidth: 1))
        }
        .buttonStyle(PressableStyle())
        .disabled(st.busy)
    }

    private func go(title: String, exercises: [SelfExerciseDraft], routineId: String? = nil) {
        Task {
            if let id = await st.start(title: title, exercises: exercises, routineId: routineId, open: false) {
                dismiss()
                st.openAfterSheet(id)
            }
        }
    }
}

// MARK: - SD5 · Add exercise (autofills from the exercise library)

struct AddExerciseSheet: View {
    @ObservedObject private var catalog = ExerciseCatalog.shared
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let pick: (String, APICatalogExercise?) -> Void

    @State private var query = ""
    @State private var group = ""
    @FocusState private var focused: Bool

    private let groups: [(String, [String])] = [
        ("Chest", ["Chest"]), ("Back", ["Back"]), ("Legs", ["Quads", "Hamstrings", "Glutes", "Calves"]),
        ("Shoulders", ["Shoulders"]), ("Arms", ["Biceps", "Triceps", "Forearms"]), ("Core", ["Core"]), ("Full body", ["Full Body", "Cardio"])]

    private var q: String { query.trimmingCharacters(in: .whitespaces) }

    private var results: [APICatalogExercise] {
        let base = q.isEmpty ? catalog.items.sorted { $0.name < $1.name } : catalog.search(q)
        guard !group.isEmpty, let gs = groups.first(where: { $0.0 == group })?.1 else { return base }
        return base.filter { gs.contains($0.muscleGroup) }
    }

    /// Lifts they've logged lately, newest first (shown before typing).
    private var recent: [String] {
        var seen = Set<String>(), out: [String] = []
        for w in store.workouts.filter({ $0.completed }).sorted(by: { $0.date > $1.date }) {
            for e in w.exercises where !seen.contains(e.name) { seen.insert(e.name); out.append(e.name) }
            if out.count >= 6 { break }
        }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add exercise").font(BrandFont.display(30)).foregroundColor(Brand.text)
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .bold)).foregroundColor(Brand.text)
                TextField("", text: $query, prompt: Text("Search 190+ lifts · db, rdl, ohp work").foregroundColor(Brand.mute))
                    .font(BrandFont.body(16, .semibold)).foregroundColor(Brand.text)
                    .autocorrectionDisabled().textInputAutocapitalization(.words)
                    .focused($focused).submitLabel(.done)
                    .onSubmit { if let top = results.first, !q.isEmpty { choose(top.name, top) } }
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(Brand.mute) }
                }
            }
            .padding(.horizontal, 14).frame(height: 46)
            .background(RoundedRectangle(cornerRadius: 14).fill(Brand.card))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(focused ? Brand.voltLine : Brand.line, lineWidth: focused ? 2 : 1))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    chip("All", group.isEmpty) { group = "" }
                    ForEach(groups, id: \.0) { g in chip(g.0, group == g.0) { group = g.0 } }
                }
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if q.isEmpty && group.isEmpty && !recent.isEmpty {
                        DSSectionHeader(title: "RECENT")
                        ForEach(recent, id: \.self) { n in
                            let item = catalog.items.first { $0.name == n }
                            resultRow(n, item)
                        }
                    }
                    if !catalog.loaded {
                        ProgressView().tint(Brand.voltText).frame(maxWidth: .infinity).padding(20)
                    } else {
                        DSSectionHeader(title: "FROM THE EXERCISE LIBRARY", subtitle: "\(catalog.items.count) lifts")
                        ForEach(results.prefix(80), id: \.stableId) { x in resultRow(x.name, x) }
                        if !q.isEmpty && !catalog.items.contains(where: { $0.name.lowercased() == q.lowercased() }) {
                            Button { choose(q.capitalizedFirst, nil) } label: {
                                HStack(spacing: 10) {
                                    SelfPlusCircle(size: 26, fill: Brand.text.opacity(0.1), ink: Brand.text)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Add “\(q)” as my own exercise").font(BrandFont.body(14, .heavy)).foregroundColor(Brand.text)
                                        Text("Stats and PRs still track it; no Watch tracking or form cues.")
                                            .font(BrandFont.body(12)).foregroundColor(Brand.mute)
                                    }
                                    Spacer()
                                }
                                .padding(12)
                                .background(RoundedRectangle(cornerRadius: 14).fill(Brand.card))
                                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Brand.line, lineWidth: 1))
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                }
                .padding(.bottom, 30)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .padding(.horizontal, 20).padding(.top, 22)
        .background(Brand.bg.ignoresSafeArea())
        .presentationDetents([.height(SheetFit.clamp(10_000))])     // a long list: stops just short of the top
        .task { if !catalog.loaded { await catalog.load() } }
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { focused = true } }
    }

    private func chip(_ t: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(BrandFont.body(12, .bold)).foregroundColor(on ? Brand.onVolt : Brand.text)
                .padding(.horizontal, 12).frame(height: 30)
                .background(Capsule().fill(on ? Brand.volt : Brand.card))
                .overlay(Capsule().stroke(on ? Color.clear : Brand.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func resultRow(_ name: String, _ x: APICatalogExercise?) -> some View {
        let last = lastTime(name)
        let detail = [x?.muscleGroup ?? "", x?.equipment ?? "", last.map { "Last time: \($0)" } ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        return Button { choose(name, x) } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    highlighted(name).font(BrandFont.body(15, .heavy)).foregroundColor(Brand.text).lineLimit(1)
                    if !detail.isEmpty { Text(detail).font(BrandFont.body(12)).foregroundColor(Brand.mute).lineLimit(1) }
                }
                Spacer(minLength: 6)
                if x != nil && SelfTrain.isTracked(name) {
                    Text("⌚ TRACKED").font(BrandFont.body(9, .heavy)).tracking(0.6).foregroundColor(Brand.text)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .overlay(Capsule().stroke(Brand.line, lineWidth: 1))
                }
                SelfPlusCircle(size: 26)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14).fill(Brand.card))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Brand.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }

    /// The typed letters in bold accent at the start of the name's words.
    private func highlighted(_ name: String) -> Text {
        guard !q.isEmpty, let r = name.range(of: q, options: [.caseInsensitive, .anchored]) ?? name.range(of: " " + q, options: .caseInsensitive) else {
            return Text(name)
        }
        let lo = r.lowerBound, hi = r.upperBound
        return Text(String(name[..<lo])) + Text(String(name[lo..<hi])).foregroundColor(Brand.voltText) + Text(String(name[hi...]))
    }

    private func lastTime(_ name: String) -> String? {
        guard let s = store.history(for: name).last, let top = s.sets.max(by: { $0.weight < $1.weight }) else { return nil }
        return "\(s.sets.count)×\(top.reps) @ \(SetTarget.weightText(top.weight, unit: false))"
    }

    private func choose(_ name: String, _ x: APICatalogExercise?) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        pick(name, x)
        dismiss()
    }
}

extension SelfTrain {
    /// Lifts the Watch counts reps and bar speed on: anything with a bar, bell or handle that moves.
    static func isTracked(_ name: String) -> Bool {
        let n = name.lowercased()
        if ["plank", "carry", "walk", "run", "bike", "row erg", "hold", "stretch", "sled", "jump rope"].contains(where: { n.contains($0) }) { return false }
        guard let x = ExerciseCatalog.shared.items.first(where: { $0.name.lowercased() == n }) else { return false }
        return x.muscleGroup != "Cardio"
    }
}

// MARK: - The workout card, for a workout they built (SD4, SD6)

/// The big dashed + at the end of the exercises.
struct SelfAddExerciseButton: View {
    let workoutId: String
    var empty = false
    @EnvironmentObject var store: AppStore
    @State private var picking = false
    @State private var adding = false

    var body: some View {
        VStack(spacing: 14) {
            Button { picking = true } label: {
                HStack(spacing: 12) {
                    if adding { ProgressView().tint(Brand.voltText) } else { SelfPlusCircle(size: 36) }
                    Text("Add exercise").font(BrandFont.body(16, .heavy)).foregroundColor(Brand.text)
                }
                .frame(maxWidth: .infinity).frame(height: 64)
                .background(RoundedRectangle(cornerRadius: 20).fill(Brand.volt.opacity(0.07)))
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Brand.voltLine, style: StrokeStyle(lineWidth: 2, dash: [7, 5])))
            }
            .buttonStyle(PressableStyle())
            .disabled(adding)
            if empty {
                SelfGhostCard(minHeight: 90) {
                    Text("Your exercises stack up here, each with its own sets.")
                        .font(BrandFont.body(13)).foregroundColor(Brand.mute).frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                }
            }
        }
        .sheet(isPresented: $picking) {
            AddExerciseSheet { name, item in
                adding = true
                Task {
                    _ = await SelfTrain.shared.addExercise(to: workoutId, name: name, item: item)
                    adding = false
                }
            }
            .environmentObject(store)
            .presentationDragIndicator(.visible)
        }
    }
}

/// + Add set (copies the set above), under a card's sets.
struct SelfAddSetRow: View {
    let workoutId: String
    let exercise: Exercise
    @State private var adding = false

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color.clear).frame(height: 1)
                .overlay(Rectangle().stroke(SelfStyle.dash, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
            Button {
                adding = true
                Task { await SelfTrain.shared.addSet(to: workoutId, exerciseId: exercise.id); adding = false }
            } label: {
                HStack(spacing: 10) {
                    if adding { ProgressView().tint(Brand.voltText).frame(width: 28, height: 28) } else { SelfPlusCircle(size: 28) }
                    Text("Add set").font(BrandFont.body(14, .heavy)).foregroundColor(Brand.text)
                    Spacer()
                    Text(exercise.sets.isEmpty ? "starts from your last set" : "copies the set above")
                        .font(BrandFont.body(11)).foregroundColor(Brand.mute)
                }
                .padding(.top, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(adding)
        }
    }
}

/// ⋯ on a card: move up or down, remove the exercise, remove the last unlogged set.
struct SelfExerciseMenu: View {
    let workoutId: String
    let exercise: Exercise
    let index: Int
    let total: Int

    var body: some View {
        Menu {
            if index > 0 {
                Button { SelfTrain.shared.move(workoutId, exerciseId: exercise.id, by: -1) } label: { Label("Move up", systemImage: "arrow.up") }
            }
            if index < total - 1 {
                Button { SelfTrain.shared.move(workoutId, exerciseId: exercise.id, by: 1) } label: { Label("Move down", systemImage: "arrow.down") }
            }
            if let last = exercise.sets.last, last.loggedReps == nil, exercise.sets.count > 1 {
                Button { SelfTrain.shared.removeSet(from: workoutId, exerciseId: exercise.id, setId: last.id) } label: {
                    Label("Remove the last set", systemImage: "minus.circle")
                }
            }
            if !exercise.sets.contains(where: { $0.loggedReps != nil }) {
                Button(role: .destructive) { SelfTrain.shared.removeExercise(from: workoutId, exerciseId: exercise.id) } label: {
                    Label("Remove exercise", systemImage: "trash")
                }
            }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 15, weight: .bold)).foregroundColor(Brand.mute)
                .frame(width: 30, height: 30).contentShape(Rectangle())
        }
        .accessibilityLabel("Exercise options")
    }
}

/// "Try 190 (+5)": hit every rep last time → a little more.
struct SelfSuggestionChip: View {
    let exercise: Exercise
    let workoutId: String
    var body: some View {
        if let s = SelfTrain.shared.suggestion(for: exercise.name, excluding: workoutId), s.up > 0 {
            DSChip(text: "Try \(SetTarget.weightText(s.weight, unit: false)) (+\(SetTarget.weightText(s.up, unit: false)))",
                   icon: "arrow.up", color: Brand.volt, filled: true)
        }
    }
}

/// Tap the title to name the workout.
struct SelfTitleEditor: View {
    let workout: Workout
    @State private var editing = false
    @State private var text = ""

    var body: some View {
        Button { text = workout.title == "Workout" ? "" : workout.title; editing = true } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(workout.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()).uppercased())
                    .font(BrandFont.body(11, .heavy)).tracking(1.4).foregroundColor(Brand.mute)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(workout.title == "Workout" ? "Untitled workout" : workout.title)
                        .font(BrandFont.display(30)).foregroundColor(Brand.text).lineLimit(2).minimumScaleFactor(0.7)
                    Image(systemName: "pencil").font(.system(size: 13, weight: .bold)).foregroundColor(Brand.mute)
                }
                if workout.exercises.isEmpty {
                    Text("Tap to name it · the clock starts when you log your first set")
                        .font(BrandFont.body(12)).foregroundColor(Brand.mute)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .alert("Name this workout", isPresented: $editing) {
            TextField("Push Day", text: $text)
            Button("Save") { SelfTrain.shared.rename(workout.id, to: text) }
            Button("Cancel", role: .cancel) {}
        }
    }
}

// MARK: - SD7 · Finish: recap, PRs, save as a routine

struct SelfRecap: Identifiable, Equatable { let id: String }

struct SelfRecapView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var st = SelfTrain.shared
    @Environment(\.dismiss) private var dismiss
    let workoutId: String
    @State private var saving = false
    @State private var saved: SelfRoutine?

    private var w: Workout? { store.workouts.first { $0.id == workoutId } }

    var body: some View {
        NavigationStack {
            ZStack {
                Brand.bg.ignoresSafeArea()
                CelebrationConfetti(pieces: 120, loop: false).ignoresSafeArea()
                ScrollView {
                    if let w { content(w) }
                }
            }
            .navigationDestination(item: $saved) { r in
                ScheduleRoutineView(routine: r) { dismiss() }
            }
        }
        .tint(Brand.voltText)
    }

    private func content(_ w: Workout) -> some View {
        let sets = w.exercises.flatMap { $0.sets }.filter { $0.loggedReps != nil }
        let moved = sets.reduce(0.0) { $0 + Double($1.loggedReps ?? 0) * ($1.loggedWeight ?? 0) }
        let prs = store.personalRecords.filter { p in Calendar.training.isDate(p.date, inSameDayAs: w.date) && w.exercises.contains { $0.name == p.exercise } }
        let minutes = Self.minutes(w)
        let fromRoutine = st.routineOf[w.id] != nil
        return VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 6) {
                CelebrationBadge(size: 72, box: 150) {
                    Image(systemName: "checkmark").font(.system(size: 30, weight: .heavy))
                }
                Text("WORKOUT DONE\(minutes > 0 ? " · \(minutes) MIN" : "")").font(BrandFont.body(11, .heavy)).tracking(3).foregroundColor(Brand.text)
                Text(w.title).font(BrandFont.display(44)).foregroundColor(Brand.text).lineLimit(2).minimumScaleFactor(0.6)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            HStack(spacing: 8) {
                stat(StatsUnits.weightText(moved, unit: false), "\(StatsUnits.weightLabel.uppercased()) MOVED")
                stat("\(sets.count)", "SETS")
                stat("\(prs.count)", prs.count == 1 ? "PR" : "PRs")
            }
            ForEach(prs) { p in
                HStack(spacing: 10) {
                    Image(systemName: "trophy.fill").font(.system(size: 13, weight: .bold)).foregroundColor(Brand.onVolt)
                        .frame(width: 32, height: 32).background(Circle().fill(Brand.volt))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(p.exercise) \(SetTarget.weightText(p.weight, unit: false)) × \(p.reps) · new PR").font(BrandFont.body(14, .heavy)).foregroundColor(Brand.text)
                        Text(prLine(p)).font(BrandFont.body(12)).foregroundColor(Brand.mute)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(padding: 12)
            }
            if !fromRoutine && !w.exercises.isEmpty {
                Button { save(w) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "repeat").font(.system(size: 14, weight: .bold)).foregroundColor(Brand.text)
                            .frame(width: 32, height: 32).background(Circle().fill(Brand.text.opacity(0.06)))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(saving ? "Saving…" : "Save as a routine").font(BrandFont.body(15, .heavy)).foregroundColor(Brand.text)
                            Text("One-tap start next time, and schedule it out").font(BrandFont.body(12)).foregroundColor(Brand.mute)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundColor(SelfStyle.dash)
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 18).fill(Brand.card))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(Brand.voltLine, lineWidth: 2))
                }
                .buttonStyle(PressableStyle())
                .disabled(saving)
            }
            VStack(spacing: 10) {
                Button {
                    st.sharePreset = .recap(workoutId: w.id)
                    dismiss()
                    store.select(.share)
                } label: { Label("Share my recap", systemImage: "square.and.arrow.up") }
                    .buttonStyle(DSButtonStyle(kind: .primary))
                Button("Done") { dismiss() }.buttonStyle(DSButtonStyle(kind: .secondary))
            }
            .padding(.top, 6)
        }
        .padding(20).padding(.top, 30)
    }

    private func stat(_ v: String, _ l: String) -> some View {
        VStack(spacing: 2) {
            Text(v).font(BrandFont.display(28)).foregroundColor(Brand.text).lineLimit(1).minimumScaleFactor(0.6)
            Text(l).font(BrandFont.body(9, .heavy)).tracking(1.2).foregroundColor(Brand.mute)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 16).fill(Brand.card))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Brand.line, lineWidth: 1))
    }

    /// "+5 lb on your best · goal: Bench 225 is 70% there"
    private func prLine(_ p: PersonalRecord) -> String {
        var t = p.isFirstEver ? "Your first one on the board" : "+\(SetTarget.weightText(p.gain)) on your best"
        if let g = st.activeGoals.first(where: { $0.doc.exercise == p.exercise && $0.reachedAt == nil }) {
            let pr = GoalMath.progress(g, store: store)
            t += " · goal: \(GoalMath.title(g.doc)) is \(Int(pr.fraction * 100))% there"
        }
        return t
    }

    static func minutes(_ w: Workout) -> Int {
        let ts = w.exercises.flatMap { $0.sets }.compactMap { $0.loggedAt }
        guard let a = ts.min(), let b = ts.max() else { return 0 }
        return max(1, Int(b.timeIntervalSince(a) / 60) + 2)
    }

    private func save(_ w: Workout) {
        saving = true
        Task {
            saved = await st.saveRoutine(name: w.title == "Workout" ? "My routine" : w.title,
                                         exercises: w.exercises.map(SelfExerciseDraft.init))
            saving = false
        }
    }
}
