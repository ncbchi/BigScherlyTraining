import SwiftUI

// MARK: - Goals: the maths (Dec 11, 2026)
//
// Everything a goal shows is worked out here from the account's own data: logged sets (lift and
// reps goals), check-ins (body weight), finished workouts (show up). Honest by design: the odds
// come from their actual pace and how many planned days they trained, nothing else.

enum GoalMath {

    enum Odds: String {
        case likely = "Likely", possible = "Possible", atRisk = "At risk", early = "Too early to tell", done = "Reached"
        var color: Color {
            switch self {
            case .likely, .done: return Color(hex: 0x2FB36B)
            case .possible: return Brand.volt
            case .atRisk: return Color(hex: 0xF2A03D)
            case .early: return Brand.mute
            }
        }
        var icon: String {
            switch self {
            case .likely, .done: return "checkmark"
            case .possible: return "arrow.up.right"
            case .atRisk: return "exclamationmark"
            case .early: return "hourglass"
            }
        }
    }

    struct Progress {
        var start: Double
        var current: Double
        var target: Double
        var fraction: Double
        var perWeek: Double?          // their pace, in the goal's units a week (nil = not enough data)
        var projected: Date?
        var weeksLeft: Double
        var odds: Odds
        var reason: String
        var series: [(Date, Double)]
        var checkpointNow: Int        // this week's checkpoint (1-based)
        var checkpointCount: Int
        var onPaceWeeks: Int
        var down: Bool { target < start }
        var toGo: Double { abs(target - current) }
    }

    struct Checkpoint: Identifiable {
        var id: Int { index }
        let index: Int
        let date: Date
        let value: Double
        let text: String
    }

    // MARK: Names

    static func title(_ d: GoalDoc) -> String {
        switch d.kind {
        case "reps": return "\(short(d.exercise ?? "Lift")) \(d.sets ?? 3) × \(Int(d.target)) at \(w(d.weight ?? 0))"
        case "bodyweight": return "Body weight \(w(d.target))"
        case "showUp": return "\(Int(d.target)) a week for \(d.weeks ?? 8) weeks"
        default: return "\(short(d.exercise ?? "Lift")) \(w(d.target))"
        }
    }
    /// "Squat 315 by March 1"
    static func titleBy(_ d: GoalDoc) -> String { "\(title(d)) by \(byText(d))" }
    static func byText(_ d: GoalDoc, long: Bool = true) -> String {
        guard let by = SelfTrain.date(d.by) else { return d.by }
        return long ? by.formatted(.dateTime.month(.wide).day()) : by.formatted(.dateTime.month(.abbreviated).day())
    }
    /// "Back Squat" → "Squat", "Bench Press" → "Bench".
    static func short(_ n: String) -> String {
        let map = ["Back Squat": "Squat", "Bench Press": "Bench", "Overhead Press": "OHP", "Romanian Deadlift": "RDL"]
        return map[n] ?? n
    }
    static func w(_ lb: Double) -> String { SetTarget.weightText(lb, unit: false) }
    static func unit(_ d: GoalDoc) -> String {
        switch d.kind {
        case "reps": return "reps"
        case "showUp": return "weeks"
        default: return StatsUnits.weightLabel
        }
    }
    /// The goal's value as text: "275", "3 × 8", "212 lb", "3 of 8 weeks".
    static func valueText(_ d: GoalDoc, _ v: Double, unit u: Bool = false) -> String {
        switch d.kind {
        case "reps": return "\(d.sets ?? 3) × \(Int(v.rounded()))"
        case "showUp": return "\(Int(v)) of \(d.weeks ?? 8) wks"
        default: return w(v) + (u ? " \(StatsUnits.weightLabel)" : "")
        }
    }
    static func toGoText(_ d: GoalDoc, _ p: Progress) -> String {
        switch d.kind {
        case "reps": return "\(Int(p.toGo.rounded())) rep\(Int(p.toGo.rounded()) == 1 ? "" : "s") to go"
        case "showUp": return "\(Int(p.toGo)) week\(Int(p.toGo) == 1 ? "" : "s") to go"
        default: return "\(w(p.toGo)) \(StatsUnits.weightLabel) to go"
        }
    }
    static func chartLabel(_ d: GoalDoc) -> String {
        switch d.kind {
        case "reps": return "Reps at \(w(d.weight ?? 0))"
        case "bodyweight": return "Body weight (\(StatsUnits.weightLabel))"
        case "showUp": return "Weeks on target"
        default: return "Est. 1RM (\(StatsUnits.weightLabel))"
        }
    }

    // MARK: Values over time

    /// One point per session (lift, reps), check-in (body weight) or week (show up).
    static func series(_ d: GoalDoc, store: AppStore) -> [(Date, Double)] {
        let from = SelfTrain.date(d.startDate).map { Calendar.training.date(byAdding: .day, value: -42, to: $0) ?? $0 } ?? .distantPast
        switch d.kind {
        case "lift":
            return store.history(for: d.exercise ?? "").filter { $0.date >= from }
                .map { ($0.date, $0.estimatedOneRepMax) }.filter { $0.1 > 0 }
        case "reps":
            let wt = d.weight ?? 0, n = d.sets ?? 3, name = d.exercise ?? ""
            return store.workouts.filter { $0.completed && $0.date >= from }.sorted { $0.date < $1.date }.compactMap { w in
                guard let ex = w.exercises.first(where: { $0.name == name }) else { return nil }
                let reps = ex.sets.filter { ($0.loggedWeight ?? 0) >= wt - 0.01 }.compactMap { $0.loggedReps }.sorted(by: >)
                guard !reps.isEmpty else { return nil }
                let top = Array(reps.prefix(n)) + Array(repeating: 0, count: max(0, n - reps.count))
                return (w.date, Double(top.min() ?? 0))
            }
        case "bodyweight":
            return store.checkIns.sorted { $0.date < $1.date }.compactMap { ci in
                bodyWeight(ci).map { (ci.date, $0) }
            }
        default:     // showUp: weeks since the start that hit the target
            guard let s = SelfTrain.date(d.startDate) else { return [] }
            let cal = Calendar.training
            var out: [(Date, Double)] = [(s, 0)]
            var met = 0.0
            var wk = cal.trainingWeekStart(s)
            while wk <= Date() {
                let end = cal.date(byAdding: .day, value: 7, to: wk) ?? wk
                let n = store.workouts.filter { $0.completed && $0.date >= wk && $0.date < end }.count
                if Double(n) >= d.target { met += 1 }
                out.append((min(end, Date()), met))
                wk = end
            }
            return out
        }
    }

    static func bodyWeight(_ ci: CheckIn) -> Double? {
        guard let q = CheckInSchema.question("weight") else {
            return ci.fields.first { $0.id == "weight" }.flatMap { Double($0.value) }
        }
        return ci.fields.first { $0.id == "weight" || $0.cleanLabel == q.label }.flatMap { Double($0.value) }
    }

    /// Where they are now.
    static func currentValue(_ d: GoalDoc, series s: [(Date, Double)]) -> Double? {
        guard let last = s.last else { return nil }
        switch d.kind {
        case "lift", "reps":
            // Their best in the last six weeks: one off day doesn't drop the ring.
            let recent = s.filter { $0.0 >= Date().addingTimeInterval(-42 * 86400) }.map { $0.1 }
            return recent.max() ?? last.1
        default:
            return last.1
        }
    }

    // MARK: Progress

    static func progress(_ g: SelfGoal, store: AppStore) -> Progress { progress(g.doc, store: store) }

    static func progress(_ d: GoalDoc, store: AppStore) -> Progress {
        let s = series(d, store: store)
        let cur = currentValue(d, series: s) ?? d.start ?? 0
        let start = d.start ?? s.first?.1 ?? cur
        let target = d.target
        let span = target - start
        var frac = span == 0 ? (cur == target ? 1 : 0) : (cur - start) / span
        frac = max(0, min(1, frac))
        if d.kind == "showUp" { frac = max(0, min(1, cur / Double(max(1, d.weeks ?? 8)))) }

        let now = Date()
        let by = SelfTrain.date(d.by) ?? now
        let weeksLeft = max(0, by.timeIntervalSince(now) / (7 * 86400))
        let rate = pace(s, kind: d.kind)

        var projected: Date?
        if frac >= 1 { projected = now }
        else if let r = rate, (span >= 0 ? r > 0 : r < 0) {
            let weeks = (target - cur) / r
            if weeks < 260 { projected = now.addingTimeInterval(weeks * 7 * 86400) }
        }

        let (odds, reason) = oddsFor(d, current: cur, rate: rate, weeksLeft: weeksLeft, projected: projected, frac: frac, store: store)
        let cps = checkpointCount(d)
        let nowIdx = checkpointIndex(d, at: now, count: cps)
        return Progress(start: start, current: cur, target: target, fraction: frac, perWeek: rate, projected: projected,
                        weeksLeft: weeksLeft, odds: odds, reason: reason, series: s, checkpointNow: nowIdx,
                        checkpointCount: cps, onPaceWeeks: onPaceWeeks(d))
    }

    /// Their pace a week: the trend line through the last six weeks (two points, a week apart, at least).
    static func pace(_ s: [(Date, Double)], kind: String) -> Double? {
        if kind == "showUp" {
            guard s.count >= 2, let f = s.first, let l = s.last else { return nil }
            let wks = l.0.timeIntervalSince(f.0) / (7 * 86400)
            return wks >= 1 ? (l.1 - f.1) / wks : nil
        }
        let cutoff = Date().addingTimeInterval(-42 * 86400)
        let pts = s.filter { $0.0 >= cutoff }
        guard pts.count >= 2, let f = pts.first, let l = pts.last, l.0.timeIntervalSince(f.0) >= 6 * 86400 else { return nil }
        let xs = pts.map { $0.0.timeIntervalSince(f.0) / (7 * 86400) }
        let ys = pts.map { $0.1 }
        let mx = xs.reduce(0, +) / Double(xs.count), my = ys.reduce(0, +) / Double(ys.count)
        let num = zip(xs, ys).reduce(0) { $0 + ($1.0 - mx) * ($1.1 - my) }
        let den = xs.reduce(0) { $0 + ($1 - mx) * ($1 - mx) }
        return den > 0 ? num / den : nil
    }

    /// Planned days they actually trained, over the last four weeks.
    static func adherence(_ store: AppStore) -> (done: Int, planned: Int) {
        let from = Date().addingTimeInterval(-28 * 86400), now = Date()
        let ws = store.workouts.filter { $0.date >= from && $0.date <= now }
        return (ws.filter { $0.completed }.count, max(ws.count, ws.filter { $0.completed }.count))
    }

    static func oddsFor(_ d: GoalDoc, current: Double, rate: Double?, weeksLeft: Double, projected: Date?,
                        frac: Double, store: AppStore) -> (Odds, String) {
        if frac >= 1 { return (.done, "You got there.") }
        let a = adherence(store)
        let days = a.planned > 0 ? "You’ve trained \(a.done) of \(a.planned) planned days" : "No planned days yet"
        guard weeksLeft > 0.3 else {
            return (.atRisk, "The date is here and there’s \(toGo(d, current)) to go. Move the date, or keep chasing it.")
        }
        guard let rate else {
            let need = d.kind == "lift" ? "Log \(short(d.exercise ?? "the lift")) twice, a week apart" : (d.kind == "bodyweight" ? "Two check-ins a week apart" : "A couple more sessions")
            return (.early, "\(need), and the odds show up here.")
        }
        let need = (d.target - current) / weeksLeft
        let ratio = need == 0 ? 2 : rate / need
        let paceText = d.kind == "lift" || d.kind == "bodyweight"
            ? "\(rate >= 0 ? "added" : "dropped") about \(w(abs(rate))) \(StatsUnits.weightLabel) a week"
            : "moved about \(String(format: "%.1f", abs(rate))) a week"
        let early: String = {
            guard let p = projected, let by = SelfTrain.date(d.by) else { return "" }
            let days = Int(by.timeIntervalSince(p) / 86400)
            if days >= 7 { return " Keep that up and you get there \(days / 7 == 1 ? "a week" : "\(days / 7) weeks") early." }
            if days >= 0 { return " Keep that up and you get there right around \(byText(d))." }
            return " At this pace it’s about \(p.formatted(.dateTime.month(.abbreviated).day()))."
        }()
        if ratio >= 1 { return (.likely, "\(days) and \(paceText).\(early)") }
        if ratio >= 0.7 { return (.possible, "\(days) and \(paceText). A little more each week gets you there.\(early)") }
        return (.atRisk, "\(days) and \(paceText). You need about \(d.kind == "reps" ? String(format: "%.1f", need) : w(need)) a week now.\(early)")
    }

    static func toGo(_ d: GoalDoc, _ current: Double) -> String {
        let v = abs(d.target - current)
        return d.kind == "reps" ? "\(Int(v.rounded())) reps" : "\(w(v)) \(StatsUnits.weightLabel)"
    }

    // MARK: Checkpoints and milestones

    static func checkpointCount(_ d: GoalDoc) -> Int {
        if d.kind == "showUp" { return max(1, d.weeks ?? 8) }
        guard let s = SelfTrain.date(d.startDate), let by = SelfTrain.date(d.by) else { return 1 }
        return max(1, Int((by.timeIntervalSince(s) / (7 * 86400)).rounded()))
    }
    static func checkpointIndex(_ d: GoalDoc, at date: Date, count: Int) -> Int {
        guard let s = SelfTrain.date(d.startDate) else { return 1 }
        let k = Int(date.timeIntervalSince(Calendar.training.trainingWeekStart(s)) / (7 * 86400)) + 1
        return max(1, min(count, k))
    }

    static func checkpoints(_ g: SelfGoal, store: AppStore) -> [Checkpoint] {
        let d = g.doc
        let n = checkpointCount(d)
        let start = d.start ?? progress(d, store: store).start
        let s = SelfTrain.date(d.startDate) ?? Date()
        return (1...n).map { k in
            let v = d.kind == "showUp" ? Double(k) : start + (d.target - start) * Double(k) / Double(n)
            let date = Calendar.training.date(byAdding: .day, value: 7 * k, to: s) ?? s
            return Checkpoint(index: k, date: date, value: v, text: checkpointText(d, v))
        }
    }

    /// What a checkpoint asks for: a lift goal's as a set of 5 ("245 × 5").
    static func checkpointText(_ d: GoalDoc, _ v: Double) -> String {
        switch d.kind {
        case "lift":
            let wt = (v / (1 + 5.0 / 30) / 5).rounded() * 5
            return "\(w(wt)) × 5"
        case "reps": return "\(d.sets ?? 3) × \(Int(v.rounded())) at \(w(d.weight ?? 0))"
        case "bodyweight": return "\(w(v)) \(StatsUnits.weightLabel)"
        default: return "\(Int(d.target)) workouts this week"
        }
    }

    /// Five steps from where they started to the goal (the last one is the goal).
    static func milestones(_ g: SelfGoal) -> [Double] {
        let d = g.doc
        let start = d.start ?? 0
        if d.kind == "showUp" {
            let n = Double(d.weeks ?? 8)
            return (1...5).map { (n * Double($0) / 5).rounded(.up) }
        }
        return (1...5).map { k -> Double in
            let v = start + (d.target - start) * Double(k) / 5
            if k == 5 { return d.target }
            switch d.kind {
            case "lift": return (v / 5).rounded() * 5
            case "reps": return v.rounded()
            default: return (v * 2).rounded() / 2
            }
        }
    }

    /// Reached a value, whichever way the goal points.
    static func reached(_ g: SelfGoal, value: Double, at m: Double) -> Bool {
        let start = g.doc.start ?? value
        return g.doc.target >= start ? value >= m - 0.001 : value <= m + 0.001
    }

    /// Consecutive weeks (to now) whose checkpoint was hit.
    static func onPaceWeeks(_ d: GoalDoc) -> Int {
        let hit = Set(d.checkpointsHit)
        let now = checkpointIndex(d, at: Date(), count: checkpointCount(d))
        var k = hit.contains(now) ? now : now - 1
        var n = 0
        while k >= 1 && hit.contains(k) { n += 1; k -= 1 }
        return n
    }

    // MARK: The story

    struct StoryEvent: Identifiable {
        let id = UUID()
        let date: Date
        let icon: String
        let title: String
        let detail: String
        var big = false
        var link: AppTab? = nil
    }

    static func story(_ g: SelfGoal, store: AppStore) -> [StoryEvent] {
        let d = g.doc
        let start = SelfTrain.date(d.startDate) ?? g.createdAt
        var ev: [StoryEvent] = [StoryEvent(date: start, icon: "flag.fill", title: "Goal set",
                                           detail: "\(titleBy(d)) · started at \(valueText(d, d.start ?? 0))", big: true)]
        if let ex = d.exercise {
            let prs = store.personalRecords.filter { $0.exercise == ex && $0.date >= start }.sorted { $0.date < $1.date }
            for pr in prs {
                ev.append(StoryEvent(date: pr.date, icon: "trophy.fill", title: "New PR · \(short(ex)) \(w(pr.weight)) × \(pr.reps)",
                                     detail: "Est. 1RM \(w(pr.estimatedOneRepMax))", link: .history))
            }
        }
        let cps = checkpoints(g, store: store)
        for k in d.checkpointsHit.sorted() {
            guard let c = cps.first(where: { $0.index == k }) else { continue }
            ev.append(StoryEvent(date: min(c.date, Date()), icon: "flag.checkered", title: "Checkpoint \(k) hit · \(c.text)",
                                 detail: "\(k) of \(cps.count)", big: true))
        }
        for p in store.photos.filter({ $0.date >= start }) {
            ev.append(StoryEvent(date: p.date, icon: "photo.fill", title: "Progress photo", detail: p.category, link: .photos))
        }
        for ci in store.checkIns.filter({ $0.date >= start }) {
            let bw = bodyWeight(ci).map { "\(w($0)) \(StatsUnits.weightLabel)" } ?? "Submitted"
            ev.append(StoryEvent(date: ci.date, icon: "checkmark.seal.fill", title: "Check-in · \(bw)", detail: "", link: .checkins))
        }
        let lighter = store.workouts.filter { $0.completed && $0.date >= start && SelfTrain.shared.isLighterWorkout($0) }
        for w in lighter { ev.append(StoryEvent(date: w.date, icon: "leaf.fill", title: "Lighter week", detail: w.title)) }
        if let r = g.reachedAt {
            ev.append(StoryEvent(date: r, icon: "star.fill", title: "Goal reached", detail: titleBy(d), big: true))
        }
        return ev.sorted { $0.date > $1.date }
    }

    // MARK: Lifts that feed it

    struct Feeder: Identifiable {
        var id: String { name }
        let name: String
        let detail: String
        let change: Double?        // est. 1RM change over 4 weeks (lb); nil = not trained yet
        let inRoutine: Bool
    }

    static func feeders(_ d: GoalDoc, store: AppStore) -> [Feeder] {
        guard let main = d.exercise, d.kind == "lift" || d.kind == "reps" else { return [] }
        let cat = ExerciseCatalog.shared.items
        let group = cat.first { $0.name == main }?.muscleGroup ?? ""
        let words = Set(main.lowercased().split(separator: " ").map(String.init)).subtracting(["barbell", "dumbbell", "back"])
        func shares(_ x: APICatalogExercise) -> Bool { let n = x.name.lowercased(); return words.contains { n.contains($0) } }
        let candidates = cat.filter { $0.name != main && ((!group.isEmpty && $0.muscleGroup == group) || shares($0)) }
        let logged = Set(store.workouts.flatMap { $0.exercises.map { $0.name } })
        let inRoutines = Set(SelfTrain.shared.routines.flatMap { $0.exercises.map { $0.name } })
        var out: [Feeder] = []
        for c in candidates where logged.contains(c.name) {
            let h = store.history(for: c.name)
            let recent = h.filter { $0.date >= Date().addingTimeInterval(-28 * 86400) }
            let change = (recent.last?.estimatedOneRepMax ?? 0) - (recent.first?.estimatedOneRepMax ?? 0)
            let last = h.last.map { s in "\(s.sets.count)×\(s.sets.first?.reps ?? 0) @ \(w(s.topWeight))" } ?? ""
            out.append(Feeder(name: c.name, detail: last, change: recent.count >= 2 ? change : nil, inRoutine: inRoutines.contains(c.name)))
        }
        // One they don't do yet, from the same pattern.
        if let fresh = candidates.first(where: { !logged.contains($0.name) && shares($0) }) ?? candidates.first(where: { !logged.contains($0.name) }) {
            out.append(Feeder(name: fresh.name, detail: "Not in a routine yet", change: nil, inRoutine: false))
        }
        return Array(out.prefix(4))
    }

    // MARK: What if…

    struct Plan: Equatable {
        var jump: Double      // lb a week on the working sets
        var days: Int         // days a week that train the lift
        var sets: Int         // working sets a session
    }

    /// Today's plan for the goal's lift: from the routine that has it, else a sensible guess.
    static func currentPlan(_ d: GoalDoc) -> Plan {
        let st = SelfTrain.shared
        let name = d.exercise ?? ""
        let rs = st.routines.filter { $0.exercises.contains { $0.name == name } }
        let days = max(1, rs.reduce(0) { $0 + ($1.schedule?.days.count ?? 1) })
        let sets = rs.first?.exercises.first { $0.name == name }?.sets.count ?? 3
        let ramp = rs.compactMap { $0.schedule?.ramps[name] }.first
        let jump = ramp?.kind == "weight" || ramp?.kind == "goal" ? (ramp?.amount ?? 5) : 5
        return Plan(jump: jump, days: min(4, days), sets: sets)
    }

    /// The est. 1RM gained a week on a plan. More days and sets help less than more weight,
    /// and big jumps stall after a few weeks (folded in as diminishing returns).
    static func weeklyGain(_ p: Plan, base: Plan, basePace: Double?) -> Double {
        let perJump = p.jump * (1 + 5.0 / 30)
        let dayF = 1 + 0.18 * Double(p.days - base.days)
        let setF = 1 + 0.06 * Double(p.sets - base.sets)
        var g = perJump * max(0.5, dayF) * max(0.7, setF)
        if p.jump > 7.5 { g *= 0.8 }
        if let bp = basePace, p == base { g = bp }           // the current plan is their real pace
        return max(0, g)
    }

    static func isAggressive(_ p: Plan) -> Bool { p.jump >= 10 || p.days >= 4 || p.sets >= 6 }
}
