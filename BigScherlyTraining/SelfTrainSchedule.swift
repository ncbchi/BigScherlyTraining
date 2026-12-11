import SwiftUI
import UIKit

// MARK: - Train on your own: save, schedule and ramp a routine (Dec 11, 2026)
// Mockups SD8 (save & schedule), SD9 (ramp one lift), SD13 (the plan + new-block nudge).

/// Name a new routine (from a finished workout or a new block), save it, then schedule it.
struct SaveRoutineView: View {
    @ObservedObject private var st = SelfTrain.shared
    @State var name: String
    let exercises: [SelfExerciseDraft]
    var note: String? = nil
    let onDone: () -> Void
    @State private var saved: SelfRoutine?
    @State private var saving = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("NAME").font(BrandFont.body(11, .heavy)).tracking(1.2).foregroundColor(Brand.mute)
                    TextField("Push Day", text: $name).font(BrandFont.body(22, .heavy)).foregroundColor(Brand.text)
                }
                .card(padding: 14)
                if let note { Text(note).font(BrandFont.body(12)).foregroundColor(Brand.mute).fixedSize(horizontal: false, vertical: true) }
                VStack(spacing: 0) {
                    ForEach(exercises) { e in
                        HStack {
                            Text(e.name).font(BrandFont.body(14, .bold)).foregroundColor(Brand.text)
                            Spacer()
                            Text("\(e.sets.count) × \(e.sets.first?.reps ?? 0)").font(BrandFont.body(12, .semibold)).foregroundColor(Brand.mute)
                        }
                        .padding(.vertical, 10)
                        Rectangle().fill(Brand.line).frame(height: 1)
                    }
                }
                .card(padding: 14)
                Button {
                    saving = true
                    Task {
                        saved = await st.saveRoutine(name: name.trimmingCharacters(in: .whitespaces).isEmpty ? "My routine" : name, exercises: exercises)
                        saving = false
                    }
                } label: { Label(saving ? "Saving…" : "Save, then schedule it", systemImage: "calendar") }
                    .buttonStyle(DSButtonStyle(kind: .primary))
                    .disabled(saving)
            }
            .padding(20)
        }
        .sheetFitsScrollContent()
        .background(Brand.bg.ignoresSafeArea())
        .navigationTitle("New routine").navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $saved) { r in ScheduleRoutineView(routine: r, onDone: onDone) }
    }
}

// MARK: - SD8 · Save & schedule

struct ScheduleRoutineView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var st = SelfTrain.shared
    let routine: SelfRoutine
    let onDone: () -> Void

    @State private var name = ""
    @State private var days: Set<Int> = []
    @State private var start = Date()
    @State private var weeks = 6
    @State private var deloadEvery = 4
    @State private var remindAfter = 6
    @State private var ramps: [String: SelfRamp] = [:]
    @State private var editing: RampTarget?
    @State private var saving = false
    @State private var loaded = false

    struct RampTarget: Identifiable { var id: String { name }; let name: String }

    private var schedule: SelfSchedule {
        var s = routine.schedule ?? SelfSchedule(days: [], start: SelfTrain.day(start), weeks: weeks)
        s.days = days.sorted(); s.start = SelfTrain.day(start); s.weeks = weeks
        s.deloadEvery = deloadEvery; s.remindAfter = remindAfter; s.ramps = ramps
        return s
    }
    private var plan: [SelfTrain.PlannedDay] {
        var r = routine
        r.name = name
        return SelfTrain.plan(r, schedule, goals: st.goals, store: store)
    }
    private var ends: Date? { plan.last?.date }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("NAME").font(BrandFont.body(11, .heavy)).tracking(1.2).foregroundColor(Brand.mute)
                    TextField("Push Day", text: $name).font(BrandFont.body(22, .heavy)).foregroundColor(Brand.text)
                    Text("\(routine.exercises.count) exercises · \(routine.setCount) sets · about \(routine.minutes) min")
                        .font(BrandFont.body(12)).foregroundColor(Brand.mute)
                }
                .card(padding: 14)

                DSSectionHeader(title: "SCHEDULE IT")
                VStack(alignment: .leading, spacing: 10) {
                    Text("Which days").font(BrandFont.body(13)).foregroundColor(Brand.mute)
                    HStack {
                        ForEach(1...7, id: \.self) { d in
                            let on = days.contains(d)
                            Button {
                                if on { days.remove(d) } else { days.insert(d) }
                                UISelectionFeedbackGenerator().selectionChanged()
                            } label: {
                                Text(Calendar.trainingWeekdayLetters[d - 1]).font(BrandFont.body(13, .heavy))
                                    .foregroundColor(on ? Brand.onVolt : Brand.text)
                                    .frame(width: 38, height: 38)
                                    .background(Circle().fill(on ? Brand.volt : Color.clear))
                                    .overlay(Circle().stroke(on ? Color.clear : Brand.line, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .frame(maxWidth: .infinity)
                        }
                    }
                    row("Starts") {
                        DatePicker("", selection: $start, in: Calendar.training.startOfDay(for: Date())..., displayedComponents: .date)
                            .labelsHidden()
                    }
                    row("Run it for") {
                        Stepper("\(weeks) week\(weeks == 1 ? "" : "s")", value: $weeks, in: 1...16)
                            .font(BrandFont.body(14, .heavy)).fixedSize()
                    }
                    row("Ends") {
                        Text(ends.map { $0.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) } ?? "—")
                            .font(BrandFont.body(14, .heavy)).foregroundColor(Brand.text)
                    }
                }
                .card(padding: 14)

                DSSectionHeader(title: "RAMP IT UP", subtitle: "each week")
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(routine.exercises) { e in
                        Button { editing = RampTarget(name: e.name) } label: {
                            HStack(spacing: 10) {
                                Text(e.name).font(BrandFont.body(14, .heavy)).foregroundColor(Brand.text).lineLimit(1)
                                Spacer(minLength: 6)
                                Text((ramps[e.name] ?? .same).label(sets: e.sets.count))
                                    .font(BrandFont.body(12, .semibold)).foregroundColor(Brand.text).lineLimit(1)
                                    .padding(.horizontal, 10).padding(.vertical, 4)
                                    .background(Capsule().fill(Brand.volt.opacity(0.14)))
                                    .overlay(Capsule().stroke(Brand.voltLine, lineWidth: 1))
                                Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundColor(SelfStyle.dash)
                            }
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Rectangle().fill(Brand.line).frame(height: 1)
                    }
                    Text("The planned numbers are written into each future workout. Miss reps and the next one suggests the same weight instead of climbing.")
                        .font(BrandFont.body(12)).foregroundColor(Brand.mute).padding(.top, 10)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .card(padding: 14)

                DSSectionHeader(title: "KEEP IT FRESH")
                VStack(spacing: 0) {
                    row("Lighter week") {
                        Picker("", selection: $deloadEvery) {
                            Text("Off").tag(0)
                            ForEach([3, 4, 5, 6], id: \.self) { n in Text("Every \(n)th week").tag(n) }
                        }
                        .labelsHidden().tint(Brand.voltText)
                    }
                    row("New-block reminder") {
                        Picker("", selection: $remindAfter) {
                            Text("Off").tag(0)
                            ForEach([4, 6, 8, 10, 12], id: \.self) { n in Text("After \(n) weeks").tag(n) }
                        }
                        .labelsHidden().tint(Brand.voltText)
                    }
                }
                .card(padding: 14)

                Button { save() } label: {
                    Label(saving ? "Scheduling…" : "Save & schedule \(plan.count) workout\(plan.count == 1 ? "" : "s")", systemImage: "calendar")
                }
                .buttonStyle(DSButtonStyle(kind: .primary))
                .disabled(saving || days.isEmpty || plan.isEmpty)
                if routine.schedule != nil {
                    Button("Take it off the calendar") {
                        Task { await st.unschedule(routine); onDone() }
                    }
                    .font(BrandFont.body(13, .semibold)).foregroundColor(Brand.mute).frame(maxWidth: .infinity)
                }
            }
            .padding(20).padding(.bottom, 20)
        }
        .sheetFitsScrollContent()
        .background(Brand.bg.ignoresSafeArea())
        .navigationTitle(routine.schedule == nil ? "Save routine" : "Schedule").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { t in
            let e = routine.exercises.first { $0.name == t.name } ?? SelfExerciseDraft(name: t.name)
            RampEditorSheet(exercise: e, weeks: weeks, deloadEvery: deloadEvery,
                            ramp: Binding(get: { ramps[t.name] ?? .same }, set: { ramps[t.name] = $0 }))
                .environmentObject(store)
                .presentationDragIndicator(.visible)
        }
        .onAppear(perform: load)
    }

    private func row<V: View>(_ label: String, @ViewBuilder _ v: () -> V) -> some View {
        HStack {
            Text(label).font(BrandFont.body(14)).foregroundColor(Brand.text)
            Spacer()
            v()
        }
        .padding(.vertical, 6)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        name = routine.name
        if let s = routine.schedule {
            days = Set(s.days); start = SelfTrain.date(s.start) ?? Date(); weeks = s.weeks
            deloadEvery = s.deloadEvery; remindAfter = s.remindAfter; ramps = s.ramps
            return
        }
        // Days: their planned days not already taken by another scheduled routine (two by default).
        let taken = Set(st.routines.compactMap { $0.schedule?.days }.flatMap { $0 })
        let planned = st.plannedWeekdays
        let free = planned.filter { !taken.contains($0) }
        days = Set((free.count >= 2 ? free : planned).prefix(2))
        // Starts on the next of those days.
        let cal = Calendar.training
        let today = cal.startOfDay(for: Date())
        start = (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: today) }.first { days.contains(SelfTrain.weekday($0)) } ?? today
        for e in routine.exercises { ramps[e.name] = defaultRamp(e) }
    }

    /// A goal's lift climbs toward the goal; heavy lifts add weight; light ones add reps; the rest stay.
    private func defaultRamp(_ e: SelfExerciseDraft) -> SelfRamp {
        if let g = st.activeGoals.first(where: { $0.doc.exercise == e.name && $0.reachedAt == nil }) {
            return SelfRamp(kind: "goal", amount: 5, goalId: g.id)
        }
        let w = e.sets.first?.weight ?? 0
        if w >= 95 { return SelfRamp(kind: "weight", amount: SelfTrain.step(for: e.name, weight: w)) }
        if w > 0 { return SelfRamp(kind: "reps", amount: 5, repTop: max((e.sets.first?.reps ?? 8) + 2, 10)) }
        return .same
    }

    private func save() {
        saving = true
        Task {
            var r = routine
            if !name.trimmingCharacters(in: .whitespaces).isEmpty && name != routine.name {
                r.name = name
                await st.updateRoutine(r)
            }
            if let n = await st.schedule(r, schedule) {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                WorkoutActions.shared.show("\(r.name): \(n) workout\(n == 1 ? "" : "s") on your calendar")
                onDone()
            }
            saving = false
        }
    }
}

// MARK: - SD9 · Ramp one lift

struct RampEditorSheet: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var st = SelfTrain.shared
    @Environment(\.dismiss) private var dismiss
    let exercise: SelfExerciseDraft
    let weeks: Int
    let deloadEvery: Int
    @Binding var ramp: SelfRamp

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Ramp · \(exercise.name)").font(BrandFont.display(30)).foregroundColor(Brand.text)
                    .lineLimit(2).minimumScaleFactor(0.7)
                kind("weight", "Add weight", "+\(SetTarget.weightText(ramp.amount)) each week")
                kind("reps", "Add reps, then weight", "Climb to \(sets)×\(ramp.repTop), then +\(SetTarget.weightText(ramp.amount)) and back to \(sets)×\(exercise.sets.first?.reps ?? 8)")
                kind("sets", "Add sets", ramp.setEvery == 1 ? "One more set every week" : "One more set every \(ramp.setEvery) weeks")
                if let g = goal {
                    kind("goal", "Toward my goal", "\(GoalMath.titleBy(g.doc)): works out the jumps")
                }
                kind("same", "Keep the same", "Same sets, reps and weight every week")

                switch ramp.kind {
                case "weight", "reps":
                    HStack(spacing: 8) {
                        Text("Amount").font(BrandFont.body(13)).foregroundColor(Brand.mute)
                        ForEach([2.5, 5, 10], id: \.self) { a in
                            Button { ramp.amount = a } label: {
                                DSChip(text: "+\(SetTarget.weightText(a, unit: false))", color: Brand.volt, filled: ramp.amount == a)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if ramp.kind == "reps" {
                        Stepper("Climb to \(ramp.repTop) reps", value: $ramp.repTop, in: max(2, (exercise.sets.first?.reps ?? 5) + 1)...30)
                            .font(BrandFont.body(14, .semibold)).foregroundColor(Brand.text)
                    }
                case "sets":
                    Stepper(ramp.setEvery == 1 ? "Every week" : "Every \(ramp.setEvery) weeks", value: $ramp.setEvery, in: 1...4)
                        .font(BrandFont.body(14, .semibold)).foregroundColor(Brand.text)
                default:
                    EmptyView()
                }

                DSSectionHeader(title: "PREVIEW").padding(.top, 6)
                VStack(spacing: 0) {
                    ForEach(preview, id: \.week) { p in
                        HStack {
                            Text("Week \(p.week)").font(BrandFont.body(13, .heavy)).foregroundColor(Brand.text).frame(width: 70, alignment: .leading)
                            Text(p.text).font(BrandFont.body(13)).foregroundColor(Brand.text)
                            Spacer()
                            Text(p.lighter ? "Lighter" : "").font(BrandFont.body(12)).foregroundColor(Brand.mute)
                        }
                        .padding(.vertical, 8).padding(.horizontal, 6)
                        .background(p.lighter ? Brand.text.opacity(0.05) : Color.clear)
                        Rectangle().fill(Brand.line).frame(height: 1)
                    }
                }
                .card(padding: 12)
                Button("Done") { dismiss() }.buttonStyle(DSButtonStyle(kind: .primary))
            }
            .padding(20).padding(.top, 10)
        }
        .sheetFitsScrollContent()
        .background(Brand.bg.ignoresSafeArea())
    }

    private var sets: Int { exercise.sets.count }
    private var goal: SelfGoal? {
        st.activeGoals.first { $0.id == ramp.goalId } ?? st.activeGoals.first { $0.doc.exercise == exercise.name && $0.reachedAt == nil }
    }

    private func kind(_ k: String, _ t: String, _ s: String) -> some View {
        let on = ramp.kind == k
        return Button {
            withAnimation(.spring(response: 0.3)) {
                ramp.kind = k
                if k == "goal" { ramp.goalId = goal?.id }
                if k == "reps" && ramp.repTop <= (exercise.sets.first?.reps ?? 8) { ramp.repTop = (exercise.sets.first?.reps ?? 8) + 2 }
            }
        } label: {
            HStack(spacing: 12) {
                Circle().strokeBorder(on ? Brand.voltLine : SelfStyle.dash, lineWidth: on ? 6 : 1.5).frame(width: 20, height: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(t).font(BrandFont.body(14, .heavy)).foregroundColor(Brand.text)
                    Text(s).font(BrandFont.body(12)).foregroundColor(Brand.mute).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14).fill(Brand.card))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(on ? Brand.voltLine : Brand.line, lineWidth: on ? 2 : 1))
        }
        .buttonStyle(PressableStyle())
    }

    private struct Row { let week: Int; let text: String; let lighter: Bool }

    private var preview: [Row] {
        var climbs = 0
        return (1...max(1, weeks)).map { w in
            let lighter = deloadEvery > 0 && w % deloadEvery == 0
            var e = SelfTrain.ramped(exercise, ramp: ramp, step: climbs, goals: st.goals, store: store)
            if lighter { e = SelfTrain.lightened(e) } else { climbs += 1 }
            let f = e.sets.first
            let wt = (f?.weight ?? 0) > 0 ? " @ \(SetTarget.weightText(f?.weight ?? 0, unit: false))" : ""
            return Row(week: w, text: "\(e.sets.count) × \(f?.reps ?? 0)\(wt)", lighter: lighter)
        }
    }
}

// MARK: - SD13 · The plan, week by week

struct RoutinePlanView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var st = SelfTrain.shared
    let routine: SelfRoutine
    private let cal = Calendar.training

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                DSScreenHeader(eyebrow: "Calendar", title: "Your plan")
                if let n = st.blockNudge, n.routine.id == routine.id { SelfBlockNudgeCard(nudge: n) }
                VStack(spacing: 10) {
                    HStack(spacing: 4) {
                        ForEach(0..<7, id: \.self) { i in
                            Text(Calendar.trainingWeekdayLetters[i]).font(BrandFont.body(10, .heavy)).foregroundColor(Brand.mute)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    ForEach(weeks, id: \.self) { wk in week(wk) }
                }
                .card(padding: 14)
                Text("Filled = scheduled. Dashed = a lighter week. “New block” copies \(routine.name) as a starting point with a few exercises swapped for similar ones from the library; keep or change any.")
                    .font(BrandFont.body(12)).foregroundColor(Brand.mute).fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
        }
        .sheetFitsScrollContent()
        .background(Brand.bg.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }

    private var weeks: [Date] {
        guard let s = routine.schedule, let start = SelfTrain.date(s.start) else { return [] }
        let m = cal.trainingWeekStart(start)
        return (0..<s.weeks).compactMap { cal.date(byAdding: .day, value: 7 * $0, to: m) }
    }

    private func week(_ monday: Date) -> some View {
        let s = routine.schedule
        let idx = (cal.dateComponents([.day], from: weeks.first ?? monday, to: monday).day ?? 0) / 7 + 1
        let lighter = s.map { SelfTrain.isLighter(week: idx, weekStart: monday, $0) } ?? false
        let last = idx == s?.weeks
        let names = Dictionary(uniqueKeysWithValues: st.routines.map { ($0.id, $0.name) })
        return VStack(spacing: 4) {
            HStack {
                Text(monday.formatted(.dateTime.month(.abbreviated).day())).font(BrandFont.body(11, .heavy)).foregroundColor(Brand.mute)
                Spacer()
                Text(lighter ? "Lighter week" : (last ? "Last week of the block" : "")).font(BrandFont.body(11, .heavy)).foregroundColor(Brand.text)
            }
            HStack(spacing: 4) {
                ForEach(0..<7, id: \.self) { i in
                    let day = cal.date(byAdding: .day, value: i, to: monday) ?? monday
                    let w = store.workouts.first { cal.isDate($0.date, inSameDayAs: day) && st.routineOf[$0.id] != nil }
                    let label = w.flatMap { st.routineOf[$0.id] }.flatMap { names[$0] }.map { String($0.split(separator: " ").first ?? "") } ?? ""
                    let done = w?.completed ?? false
                    Text(label).font(BrandFont.body(10, .heavy)).lineLimit(1).minimumScaleFactor(0.6)
                        .foregroundColor(w == nil ? Brand.mute : (lighter ? Brand.text : Brand.onVolt))
                        .frame(maxWidth: .infinity).frame(height: 30)
                        .background(RoundedRectangle(cornerRadius: 8).fill(w != nil && !lighter ? Brand.volt.opacity(done ? 0.55 : 1) : Color.clear))
                        .overlay(RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(SelfStyle.dash, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                            .opacity(w != nil && lighter ? 1 : 0))
                }
            }
        }
    }
}
