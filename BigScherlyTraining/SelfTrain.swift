import SwiftUI
import Combine

// MARK: - Train on your own (Dec 11, 2026) — data and logic
//
// Self-trained accounts (Coach HQ ▸ client ▸ "Trains on their own", server 2.8.0) build their
// own workouts. This file is the store and the maths; the screens are in SelfTrainViews.swift,
// SelfTrainSchedule.swift and the Goals*.swift files.
//
// Everything self-trained lives here so it can move to the separate app later in one piece.
// Server: GET/PUT /me/setup · GET /exercise-catalog · POST /workouts · PATCH /workouts/{id}/title ·
// POST/DELETE /workouts/{id}/exercises · POST/DELETE …/sets · DELETE /workouts/{id} (empty only) ·
// /routines (+ /schedule) · /goals. Weights are lb on the wire, as everywhere else.

// MARK: Models

struct SelfSetup: Codable, Equatable {
    var goal: String          // strength · muscle · fatLoss · general · sport
    var daysPerWeek: Int
    var experience: String    // new · underYear · oneToThree · threePlus

    static let goals: [(id: String, title: String, sub: String, icon: String)] = [
        ("strength", "Strength", "Lift heavier", "dumbbell.fill"),
        ("muscle", "Muscle", "Build size", "bolt.fill"),
        ("fatLoss", "Fat loss", "Lean out, keep strength", "flame.fill"),
        ("general", "General fitness", "Feel good, move well", "leaf.fill"),
        ("sport", "Sport", "Train for your season", "star.fill")]
    static let levels: [(id: String, title: String, sub: String, bars: Int)] = [
        ("new", "New to it", "We’ll start light and teach the lifts", 1),
        ("underYear", "Under a year", "Steady jumps, simple routines", 2),
        ("oneToThree", "1–3 years", "Bigger jumps, more variety", 3),
        ("threePlus", "3+ years", "Your call on everything", 4)]

    var goalTitle: String { Self.goals.first { $0.id == goal }?.title ?? "General fitness" }
    var levelTitle: String { Self.levels.first { $0.id == experience }?.title ?? "" }
    /// "picked for strength · 1–3 yrs"
    var pickedFor: String {
        let lvl = ["new": "new", "underYear": "< 1 yr", "oneToThree": "1–3 yrs", "threePlus": "3+ yrs"][experience] ?? ""
        return "picked for \(goalTitle.lowercased())\(lvl.isEmpty ? "" : " · " + lvl)"
    }
}

struct SelfSetDraft: Codable, Hashable {
    var reps: Int
    var weight: Double            // lb; 0 + rpe = you pick the weight
    var rpe: Double? = nil
}

struct SelfExerciseDraft: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var muscleGroup: String = ""
    var restSeconds: Int = 90
    var sets: [SelfSetDraft] = []

    enum CodingKeys: String, CodingKey { case name, muscleGroup, restSeconds, sets }

    init(name: String, muscleGroup: String = "", restSeconds: Int = 90, sets: [SelfSetDraft] = []) {
        self.name = name; self.muscleGroup = muscleGroup; self.restSeconds = restSeconds; self.sets = sets
    }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        muscleGroup = (try? c.decode(String.self, forKey: .muscleGroup)) ?? ""
        restSeconds = (try? c.decode(Int.self, forKey: .restSeconds)) ?? 90
        sets = (try? c.decode([SelfSetDraft].self, forKey: .sets)) ?? []
    }
    /// From a finished (or in-progress) exercise: what was logged, else the plan.
    init(_ ex: Exercise) {
        self.init(name: ex.name, muscleGroup: ex.muscleGroup, restSeconds: ex.restSeconds,
                  sets: ex.sets.map { s in
                      let w = s.loggedWeight ?? s.targetWeight
                      return SelfSetDraft(reps: s.loggedReps ?? s.targetReps, weight: w,
                                          rpe: w > 0 ? nil : (s.targetRpe ?? (s.loggedReps == nil ? 7 : nil)))
                  })
    }
    var json: [String: Any] {
        ["name": name, "muscleGroup": muscleGroup, "restSeconds": restSeconds,
         "sets": sets.map { s -> [String: Any] in
             var d: [String: Any] = ["reps": s.reps, "weight": s.weight]
             if let r = s.rpe { d["rpe"] = r }
             return d
         }]
    }
}

/// How one lift climbs week to week in a scheduled routine.
struct SelfRamp: Codable, Hashable {
    var kind: String = "weight"   // weight · reps · sets · goal · same
    var amount: Double = 5        // lb per step (weight, reps, goal)
    var repTop: Int = 10          // reps: climb to this, then add weight and drop back
    var setEvery: Int = 2         // sets: one more set every N weeks
    var goalId: String? = nil

    static let same = SelfRamp(kind: "same")

    /// "+5 lb / week", "Add reps to 3×10, then +5 lb", …
    func label(sets: Int) -> String {
        switch kind {
        case "weight": return "+\(SetTarget.weightText(amount)) / week"
        case "reps": return "Add reps to \(sets)×\(repTop), then +\(SetTarget.weightText(amount))"
        case "sets": return setEvery == 1 ? "Add a set every week" : "Add a set every \(setEvery) weeks"
        case "goal": return "Toward my goal"
        default: return "Keep the same"
        }
    }
}

struct SelfSwap: Codable, Hashable {
    var from: String
    var to: String
    var until: String             // yyyy-MM-dd (exclusive)
}

struct SelfSchedule: Codable, Hashable {
    var days: [Int]               // 1 = Monday … 7 = Sunday
    var start: String             // yyyy-MM-dd
    var weeks: Int
    var deloadEvery: Int = 4      // 0 = no lighter weeks
    var remindAfter: Int = 6      // 0 = no new-block reminder
    var ramps: [String: SelfRamp] = [:]   // by exercise name
    var lighterWeekOf: [String] = []      // extra lighter weeks (Mondays), from the plateau fixes
    var swaps: [SelfSwap] = []
    var snoozedUntil: String? = nil       // new-block reminder: "2 more weeks"
}

struct SelfRoutine: Identifiable, Decodable, Hashable {
    let id: String
    var name: String
    var exercises: [SelfExerciseDraft]
    var schedule: SelfSchedule?
    var createdAt: Date
    var updatedAt: Date

    enum CodingKeys: String, CodingKey { case id, name, exercises, schedule, createdAt, updatedAt }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        exercises = (try? c.decode([SelfExerciseDraft].self, forKey: .exercises)) ?? []
        schedule = try? c.decode(SelfSchedule.self, forKey: .schedule)
        createdAt = (try? c.decode(Date.self, forKey: .createdAt)) ?? Date()
        updatedAt = (try? c.decode(Date.self, forKey: .updatedAt)) ?? Date()
    }
    var setCount: Int { exercises.reduce(0) { $0 + $1.sets.count } }
    var minutes: Int {
        let secs = exercises.reduce(0) { $0 + $1.sets.count * (45 + $1.restSeconds) }
        return max(10, Int((Double(secs) / 60 / 5).rounded()) * 5)
    }
}

/// A custom goal. Kept as one JSON document on the server (SelfGoals.DocJson).
struct GoalDoc: Codable, Hashable {
    var kind: String              // lift · reps · bodyweight · showUp
    var exercise: String? = nil   // lift · reps
    var target: Double = 0        // lift: est. 1RM lb · reps: reps · bodyweight: lb · showUp: workouts a week
    var weight: Double? = nil     // reps: at this weight (lb)
    var sets: Int? = nil          // reps: this many sets
    var weeks: Int? = nil         // showUp: for this many weeks
    var by: String                // yyyy-MM-dd
    var start: Double? = nil      // the value when it was set
    var startDate: String         // yyyy-MM-dd
    var shareAtMilestones: Bool = true
    var showNumbers: Bool = true
    var milestonesHit: [Int] = []     // 1…5
    var checkpointsHit: [Int] = []    // 1…n
    var celebrated: Bool = false      // the Goal reached moment played

    init(kind: String, exercise: String? = nil, target: Double, weight: Double? = nil, sets: Int? = nil,
         weeks: Int? = nil, by: String, start: Double?, startDate: String) {
        self.kind = kind; self.exercise = exercise; self.target = target; self.weight = weight
        self.sets = sets; self.weeks = weeks; self.by = by; self.start = start; self.startDate = startDate
    }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        kind = (try? c.decode(String.self, forKey: .kind)) ?? "lift"
        exercise = try? c.decode(String.self, forKey: .exercise)
        target = (try? c.decode(Double.self, forKey: .target)) ?? 0
        weight = try? c.decode(Double.self, forKey: .weight)
        sets = try? c.decode(Int.self, forKey: .sets)
        weeks = try? c.decode(Int.self, forKey: .weeks)
        by = (try? c.decode(String.self, forKey: .by)) ?? SelfTrain.day(Date().addingTimeInterval(84 * 86400))
        start = try? c.decode(Double.self, forKey: .start)
        startDate = (try? c.decode(String.self, forKey: .startDate)) ?? SelfTrain.day(Date())
        shareAtMilestones = (try? c.decode(Bool.self, forKey: .shareAtMilestones)) ?? true
        showNumbers = (try? c.decode(Bool.self, forKey: .showNumbers)) ?? true
        milestonesHit = (try? c.decode([Int].self, forKey: .milestonesHit)) ?? []
        checkpointsHit = (try? c.decode([Int].self, forKey: .checkpointsHit)) ?? []
        celebrated = (try? c.decode(Bool.self, forKey: .celebrated)) ?? false
    }
}

struct SelfGoal: Identifiable, Decodable, Hashable {
    let id: String
    var doc: GoalDoc
    var isMain: Bool
    var createdAt: Date
    var reachedAt: Date?
    var archivedAt: Date?
}

// MARK: API

private struct SetupEnvelope: Decodable { let selfTrained: Bool?; let setup: SelfSetup? }
private struct ScheduleResult: Decodable {
    struct W: Decodable { let id: String; let scheduledDate: Date }
    let routine: SelfRoutine
    let added: Int
    let removed: Int
    let workouts: [W]
}

extension APIClient {
    /// PUT/POST/DELETE with a JSON body, decoding the answer.
    func send<T: Decodable>(_ method: String, _ path: String, _ body: [String: Any]? = nil) async throws -> T {
        let data = try await request(path, method: method, body: try body.map { try JSONSerialization.data(withJSONObject: $0) })
        return try decoder.decode(T.self, from: data)
    }
    func sendVoid(_ method: String, _ path: String, _ body: [String: Any]? = nil) async throws {
        _ = try await request(path, method: method, body: try body.map { try JSONSerialization.data(withJSONObject: $0) })
    }
}

/// The server's answer, decoded loosely (an error body is `{ "error": "…" }`).
struct SelfTrainError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

// MARK: - The store

@MainActor
final class SelfTrain: ObservableObject {
    static let shared = SelfTrain()

    /// This account trains on its own (from /me, server 2.8.0).
    @Published private(set) var on = UserDefaults.standard.bool(forKey: "bst_selfTrained")
    @Published private(set) var setup: SelfSetup?
    @Published private(set) var setupLoaded = false
    @Published var routines: [SelfRoutine] = []
    @Published var goals: [SelfGoal] = []
    /// workout id → routine id (from the server's routineId).
    @Published var routineOf: [String: String] = [:]
    /// A goal moment to play over the app: checkpoint, milestone, reached.
    @Published var moment: GoalMoment?
    /// The setup card is up (first open, or Settings ▸ Training setup).
    @Published var showSetup = false
    /// Opened from Settings: straight to the full setup (no invite card first).
    @Published var setupDirect = false
    @Published var busy = false
    /// Goals tab: open this goal (from Home, Stats, Awards).
    @Published var openGoalId: String?
    /// A checkpoint hit mid-workout: the quick celebration on the workout card.
    @Published var inWorkoutMoment: GoalMoment?
    /// The Share screen opens with these already on the card.
    @Published var sharePreset: GoalSharePreset?
    /// After Finish: the recap (SD7).
    @Published var recap: SelfRecap?

    private var store: AppStore { AppStore.shared }

    // MARK: Load

    func setOn(_ v: Bool) {
        on = v
        UserDefaults.standard.set(v, forKey: "bst_selfTrained")
    }

    /// Called from AppStore.loadAllFromAPI with /me's selfTrained and the workouts' routine ids.
    func didLoad(selfTrained: Bool, apiWorkouts: [APIWorkout]) {
        setOn(selfTrained && !store.isTrainer)
        var map: [String: String] = [:]
        for w in apiWorkouts { if let r = w.routineId { map[w.id] = r } }
        routineOf = map
        guard on else { routines = []; goals = []; setup = nil; setupLoaded = true; return }
        Task { await refresh() }
    }

    func refresh() async {
        async let s: SetupEnvelope? = try? await APIClient.shared.get("/me/setup")
        async let r: [SelfRoutine]? = try? await APIClient.shared.get("/routines")
        async let g: [SelfGoal]? = try? await APIClient.shared.get("/goals")
        let (env, rs, gs) = await (s, r, g)
        if let env { setup = env.setup }
        if let rs { routines = rs }
        if let gs { goals = gs }
        setupLoaded = true
        if setup == nil, on, !store.isDemoMode { showSetup = true }
        checkGoals(announce: false)
    }

    func reset() {
        setOn(false)
        setup = nil; setupLoaded = false; routines = []; goals = []; routineOf = [:]; moment = nil; showSetup = false
    }

    // MARK: Setup

    func saveSetup(_ s: SelfSetup) async {
        let body: [String: Any] = ["goal": s.goal, "daysPerWeek": s.daysPerWeek, "experience": s.experience]
        if let env: SetupEnvelope = try? await APIClient.shared.send("PUT", "/me/setup", body) {
            setup = env.setup ?? s
        } else {
            setup = s      // shown now; sent again next time it's saved
        }
        showSetup = false
    }

    /// The days of the week they train on (1 = Mon), spread out: 4 → Mon Tue Thu Fri.
    static func plannedWeekdays(_ n: Int) -> [Int] {
        switch max(1, min(7, n)) {
        case 1: return [1]
        case 2: return [1, 4]
        case 3: return [1, 3, 5]
        case 4: return [1, 2, 4, 5]
        case 5: return [1, 2, 3, 4, 5]
        case 6: return [1, 2, 3, 4, 5, 6]
        default: return [1, 2, 3, 4, 5, 6, 7]
        }
    }
    var plannedWeekdays: [Int] { Self.plannedWeekdays(setup?.daysPerWeek ?? 3) }

    // MARK: Workouts

    /// Creates a workout on the server for today and opens it in the workout card. From a sheet,
    /// pass `open: false`, close the sheet, then `openAfterSheet` (the card can't open over a sheet).
    @discardableResult
    func start(title: String, exercises: [SelfExerciseDraft], routineId: String? = nil, label: String? = nil, open: Bool = true) async -> String? {
        busy = true
        defer { busy = false }
        var body: [String: Any] = ["title": title, "date": APIClient.isoDate(Date()),
                                   "exercises": exercises.map { $0.json }]
        if let routineId { body["routineId"] = routineId }
        if let label { body["label"] = label }
        do {
            let w: APIWorkout = try await APIClient.shared.send("POST", "/workouts", body)
            insert(w)
            if open { store.openSession(w.id) }
            return w.id
        } catch {
            WorkoutActions.shared.show("Couldn’t start it. Check your connection and try again.")
            return nil
        }
    }

    func openAfterSheet(_ id: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { AppStore.shared.openSession(id) }
    }

    /// A workout from the server into the app (cues from the library filled in here).
    func insert(_ w: APIWorkout) {
        var m = w.toModel()
        for i in m.exercises.indices {
            if let x = ExerciseCatalog.shared.items.first(where: { $0.name.caseInsensitiveCompare(m.exercises[i].name) == .orderedSame }) {
                if m.exercises[i].formInstructions.isEmpty { m.exercises[i].formInstructions = x.cues }
                if m.exercises[i].videoUrl == nil { m.exercises[i].videoUrl = x.videoUrl }
            }
        }
        if let r = w.routineId { routineOf[w.id] = r }
        if let i = store.workouts.firstIndex(where: { $0.id == w.id }) { store.workouts[i] = m }
        else { store.workouts.append(m) }
    }

    func rename(_ workoutId: String, to title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count <= 60, let i = store.workouts.firstIndex(where: { $0.id == workoutId }) else { return }
        store.workouts[i].title = t
        Task { try? await APIClient.shared.patch("/workouts/\(workoutId)/title", body: ["title": t]) }
    }

    /// + Add exercise. Library lifts bring their muscle group, rest and sets × reps; the weight is
    /// last time's (with the suggestion) or blank for you to fill.
    func addExercise(to workoutId: String, name: String, item: APICatalogExercise?) async -> String? {
        let draft = draftFor(name: name, item: item)
        do {
            let e: APIExercise = try await APIClient.shared.send("POST", "/workouts/\(workoutId)/exercises", draft.json)
            guard let wi = store.workouts.firstIndex(where: { $0.id == workoutId }) else { return nil }
            var m = e.toModel()
            if let item { m.formInstructions = item.cues; m.videoUrl = item.videoUrl }
            withAnimation(.spring(response: 0.42, dampingFraction: 0.85)) { store.workouts[wi].exercises.append(m) }
            return m.id
        } catch {
            WorkoutActions.shared.show("Couldn’t add it. Check your connection and try again.")
            return nil
        }
    }

    /// + Add set: copies the set above (its weight, or what was logged on it).
    func addSet(to workoutId: String, exerciseId: String) async {
        guard let wi = store.workouts.firstIndex(where: { $0.id == workoutId }),
              let ei = store.workouts[wi].exercises.firstIndex(where: { $0.id == exerciseId }) else { return }
        let ex = store.workouts[wi].exercises[ei]
        guard ex.sets.count < 20 else { WorkoutActions.shared.show("Up to 20 sets per exercise."); return }
        let last = ex.sets.last
        let reps = last.map { $0.loggedReps ?? $0.targetReps } ?? 8
        let weight = last.map { $0.loggedWeight ?? $0.targetWeight } ?? 0
        var body: [String: Any] = ["reps": reps, "weight": weight]
        if weight <= 0, let r = last?.targetRpe { body["rpe"] = r }
        do {
            let s: APISet = try await APIClient.shared.send("POST", "/workouts/\(workoutId)/exercises/\(exerciseId)/sets", body)
            guard let wi2 = store.workouts.firstIndex(where: { $0.id == workoutId }),
                  let ei2 = store.workouts[wi2].exercises.firstIndex(where: { $0.id == exerciseId }) else { return }
            withAnimation(.spring(response: 0.38, dampingFraction: 0.85)) { store.workouts[wi2].exercises[ei2].sets.append(s.toModel()) }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } catch {
            WorkoutActions.shared.show("Couldn’t add a set. Check your connection and try again.")
        }
    }

    /// Removes a set that hasn't been logged (an added one you won't do).
    func removeSet(from workoutId: String, exerciseId: String, setId: String) {
        guard let wi = store.workouts.firstIndex(where: { $0.id == workoutId }),
              let ei = store.workouts[wi].exercises.firstIndex(where: { $0.id == exerciseId }),
              let si = store.workouts[wi].exercises[ei].sets.firstIndex(where: { $0.id == setId }),
              store.workouts[wi].exercises[ei].sets[si].loggedReps == nil else { return }
        _ = withAnimation(.spring(response: 0.38, dampingFraction: 0.85)) { store.workouts[wi].exercises[ei].sets.remove(at: si) }
        Task { try? await APIClient.shared.sendVoid("DELETE", "/workouts/\(workoutId)/exercises/\(exerciseId)/sets/\(setId)") }
    }

    func removeExercise(from workoutId: String, exerciseId: String) {
        guard let wi = store.workouts.firstIndex(where: { $0.id == workoutId }),
              let ei = store.workouts[wi].exercises.firstIndex(where: { $0.id == exerciseId }) else { return }
        _ = withAnimation(.spring(response: 0.38, dampingFraction: 0.85)) { store.workouts[wi].exercises.remove(at: ei) }
        Task { try? await APIClient.shared.sendVoid("DELETE", "/workouts/\(workoutId)/exercises/\(exerciseId)") }
    }

    func move(_ workoutId: String, exerciseId: String, by delta: Int) {
        guard let wi = store.workouts.firstIndex(where: { $0.id == workoutId }),
              let ei = store.workouts[wi].exercises.firstIndex(where: { $0.id == exerciseId }) else { return }
        let to = ei + delta
        guard store.workouts[wi].exercises.indices.contains(to) else { return }
        withAnimation(.spring(response: 0.38, dampingFraction: 0.85)) { store.workouts[wi].exercises.swapAt(ei, to) }
        let ids = store.workouts[wi].exercises.map { $0.id }
        Task { try? await APIClient.shared.sendVoid("PUT", "/workouts/\(workoutId)/exercises/order", ["ids": ids]) }
    }

    /// ✕ on a workout they made and never logged: it goes away (server too).
    func discardIfEmpty(_ workoutId: String) {
        // Only ones started from Start Workout (a scheduled routine day stays on the plan).
        guard on, routineOf[workoutId] == nil,
              let w = store.workouts.first(where: { $0.id == workoutId }), !w.completed,
              !w.exercises.contains(where: { $0.sets.contains { $0.loggedReps != nil } }),
              abs(Date().timeIntervalSince(w.date)) < 18 * 3600 else { return }
        store.workouts.removeAll { $0.id == workoutId }
        Task { try? await APIClient.shared.sendVoid("DELETE", "/workouts/\(workoutId)") }
    }

    /// Draft for a lift: the library's sets × reps, last time's weight with the suggestion.
    func draftFor(name: String, item: APICatalogExercise?) -> SelfExerciseDraft {
        let goal = setup?.goal ?? "general"
        let reps = item?.defaultReps ?? Self.defaultReps(goal: goal)
        let sets = max(1, min(6, item?.defaultSets ?? 3))
        let rest = item?.restSeconds ?? 90
        let sug = suggestion(for: name)
        let w = sug?.weight ?? 0
        return SelfExerciseDraft(name: name, muscleGroup: item?.muscleGroup ?? "", restSeconds: rest,
                                 sets: Array(repeating: SelfSetDraft(reps: sug?.reps ?? reps, weight: w, rpe: w > 0 ? nil : 7), count: sets))
    }

    static func defaultReps(goal: String) -> Int {
        switch goal {
        case "strength", "sport": return 5
        case "fatLoss": return 12
        default: return 10
        }
    }

    // MARK: Next-weight suggestion ("Try 190 (+5)")

    struct Suggestion { let weight: Double; let reps: Int; let up: Double; let reason: String }

    /// Hit every rep last time → a little more. Missed some → the same weight.
    func suggestion(for name: String, excluding workoutId: String? = nil) -> Suggestion? {
        let key = name.lowercased()
        guard let last = store.workouts
            .filter({ $0.completed && $0.id != workoutId })
            .sorted(by: { $0.date > $1.date })
            .first(where: { $0.exercises.contains { $0.name.lowercased() == key && $0.sets.contains { ($0.loggedWeight ?? 0) > 0 } } }),
              let ex = last.exercises.first(where: { $0.name.lowercased() == key }) else { return nil }
        let logged = ex.sets.filter { $0.loggedReps != nil && ($0.loggedWeight ?? 0) > 0 }
        guard let top = logged.compactMap({ $0.loggedWeight }).max() else { return nil }
        let atTop = logged.filter { $0.loggedWeight == top }
        let reps = atTop.map { $0.targetReps > 0 ? $0.targetReps : ($0.loggedReps ?? 0) }.max() ?? 5
        let hitAll = logged.allSatisfy { ($0.loggedReps ?? 0) >= max(1, $0.targetReps) }
        if hitAll {
            let step = Self.step(for: name, weight: top)
            return Suggestion(weight: top + step, reps: reps, up: step, reason: "every rep hit last time")
        }
        return Suggestion(weight: top, reps: reps, up: 0, reason: "same weight until every rep is there")
    }

    /// Lower-body and heavy lifts climb 5 lb, small lifts 2.5.
    static func step(for name: String, weight: Double) -> Double {
        let n = name.lowercased()
        if weight < 60 { return 2.5 }
        if ["squat", "deadlift", "leg press", "hip thrust", "rdl", "romanian"].contains(where: { n.contains($0) }) { return 5 }
        if weight >= 135 { return 5 }
        return 2.5
    }

    // MARK: Routines

    func saveRoutine(name: String, exercises: [SelfExerciseDraft]) async -> SelfRoutine? {
        do {
            let r: SelfRoutine = try await APIClient.shared.send("POST", "/routines",
                ["name": name, "exercises": exercises.map { $0.json }])
            routines.append(r)
            return r
        } catch {
            WorkoutActions.shared.show("Couldn’t save the routine. Check your connection and try again.")
            return nil
        }
    }

    func updateRoutine(_ r: SelfRoutine) async {
        if let x: SelfRoutine = try? await APIClient.shared.send("PUT", "/routines/\(r.id)",
            ["name": r.name, "exercises": r.exercises.map { $0.json }]),
           let i = routines.firstIndex(where: { $0.id == r.id }) {
            routines[i].name = x.name
            routines[i].exercises = x.exercises
        }
    }

    func deleteRoutine(_ r: SelfRoutine) async {
        guard (try? await APIClient.shared.sendVoid("DELETE", "/routines/\(r.id)")) != nil else {
            WorkoutActions.shared.show("Couldn’t delete it. Check your connection and try again.")
            return
        }
        routines.removeAll { $0.id == r.id }
        dropFuture(of: r.id)
    }

    /// Works out every dated workout (days, ramps, lighter weeks) and sends them. The server
    /// swaps this routine's untouched future workouts for the new ones.
    @discardableResult
    func schedule(_ r: SelfRoutine, _ s: SelfSchedule) async -> Int? {
        // Days this routine already has a workout started or done on keep it (no second copy).
        let kept = Set(store.workouts.filter { w in
            routineOf[w.id] == r.id && (w.completed || w.exercises.contains { $0.sets.contains { $0.loggedReps != nil } })
        }.map { Self.day($0.date) })
        let plan = Self.plan(r, s, goals: goals, store: store).filter { !kept.contains(Self.day($0.date)) }
        let ws: [[String: Any]] = plan.map { p in
            ["title": r.name, "date": APIClient.isoDate(p.date), "label": p.label, "routineId": r.id,
             "exercises": p.exercises.map { $0.json }]
        }
        var sched: [String: Any] = [:]
        if let d = try? JSONEncoder().encode(s), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { sched = o }
        do {
            let res: ScheduleResult = try await APIClient.shared.send("PUT", "/routines/\(r.id)/schedule",
                                                                      ["schedule": sched, "workouts": ws])
            if let i = routines.firstIndex(where: { $0.id == r.id }) { routines[i] = res.routine }
            dropFuture(of: r.id)
            for w in res.workouts {
                if let full = try? await APIClient.shared.workout(w.id) { insert(full) }
            }
            return res.added
        } catch {
            WorkoutActions.shared.show("Couldn’t schedule it. Check your connection and try again.")
            return nil
        }
    }

    func unschedule(_ r: SelfRoutine) async {
        guard (try? await APIClient.shared.sendVoid("DELETE", "/routines/\(r.id)/schedule")) != nil else { return }
        if let i = routines.firstIndex(where: { $0.id == r.id }) { routines[i].schedule = nil }
        dropFuture(of: r.id)
    }

    /// The same rule as the server: this routine's untouched workouts from a day and a half ago on.
    private func dropFuture(of routineId: String) {
        let from = Date().addingTimeInterval(-1.5 * 86400)
        store.workouts.removeAll { w in
            routineOf[w.id] == routineId && !w.completed && w.skipped != true && w.date >= from
                && !w.exercises.contains { $0.sets.contains { $0.loggedReps != nil || $0.loggedAt != nil } }
        }
    }

    /// The routine a workout came from.
    func routine(for workoutId: String) -> SelfRoutine? {
        guard let rid = routineOf[workoutId] else { return nil }
        return routines.first { $0.id == rid }
    }

    // MARK: Goals

    var activeGoals: [SelfGoal] { goals.filter { $0.archivedAt == nil } }
    var mainGoal: SelfGoal? { activeGoals.first { $0.isMain && $0.reachedAt == nil } ?? activeGoals.first { $0.reachedAt == nil } }

    func addGoal(_ d: GoalDoc) async -> SelfGoal? {
        guard let body = Self.json(d) else { return nil }
        do {
            let g: SelfGoal = try await APIClient.shared.send("POST", "/goals", ["doc": body])
            goals.append(g)
            if g.isMain { for i in goals.indices where goals[i].id != g.id { goals[i].isMain = false } }
            return g
        } catch {
            WorkoutActions.shared.show("Couldn’t save the goal. Check your connection and try again.")
            return nil
        }
    }

    func updateGoal(_ id: String, doc: GoalDoc? = nil, isMain: Bool? = nil, reached: Bool? = nil, archived: Bool? = nil) {
        guard let i = goals.firstIndex(where: { $0.id == id }) else { return }
        var body: [String: Any] = [:]
        if let doc { goals[i].doc = doc; if let j = Self.json(doc) { body["doc"] = j } }
        if let isMain {
            body["isMain"] = isMain
            if isMain { for k in goals.indices { goals[k].isMain = goals[k].id == id } } else { goals[i].isMain = false }
        }
        if let reached { body["reached"] = reached; goals[i].reachedAt = reached ? (goals[i].reachedAt ?? Date()) : nil }
        if let archived { body["archived"] = archived; goals[i].archivedAt = archived ? Date() : nil }
        Task { try? await APIClient.shared.sendVoid("PUT", "/goals/\(id)", body) }
    }

    func deleteGoal(_ id: String) {
        goals.removeAll { $0.id == id }
        Task { try? await APIClient.shared.sendVoid("DELETE", "/goals/\(id)") }
    }

    static func json(_ d: GoalDoc) -> [String: Any]? {
        guard let data = try? JSONEncoder().encode(d) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    /// After a workout is logged or finished: checkpoints, milestones and a reached goal.
    /// `announce: false` (loading) only records what's already true, without the moment.
    func checkGoals(announce: Bool = true) {
        guard on else { return }
        for g in activeGoals where g.reachedAt == nil {
            let p = GoalMath.progress(g, store: store)
            var doc = g.doc
            var moment: GoalMoment?
            // Checkpoints: this week's (and any earlier one not yet counted).
            let cps = GoalMath.checkpoints(g, store: store)
            for c in cps where c.index <= p.checkpointNow && !doc.checkpointsHit.contains(c.index) && GoalMath.reached(g, value: p.current, at: c.value) {
                doc.checkpointsHit.append(c.index)
                moment = .checkpoint(goalId: g.id, index: c.index, of: cps.count, text: c.text)
            }
            for (k, m) in GoalMath.milestones(g).enumerated() where !doc.milestonesHit.contains(k + 1) && GoalMath.reached(g, value: p.current, at: m) {
                doc.milestonesHit.append(k + 1)
                moment = .milestone(goalId: g.id, index: k + 1, value: m)
            }
            let done = p.fraction >= 1
            if done && !doc.celebrated {
                doc.celebrated = true
                moment = .reached(goalId: g.id)
            }
            if doc != g.doc { updateGoal(g.id, doc: doc, reached: done ? true : nil) }
            if announce, let moment { self.moment = moment }
        }
    }
}

enum GoalMoment: Identifiable, Equatable {
    case checkpoint(goalId: String, index: Int, of: Int, text: String)
    case milestone(goalId: String, index: Int, value: Double)
    case reached(goalId: String)

    var id: String {
        switch self {
        case .checkpoint(let g, let i, _, _): return "c-\(g)-\(i)"
        case .milestone(let g, let i, _): return "m-\(g)-\(i)"
        case .reached(let g): return "r-\(g)"
        }
    }
    var goalId: String {
        switch self {
        case .checkpoint(let g, _, _, _), .milestone(let g, _, _), .reached(let g): return g
        }
    }
}

extension APIClient {
    static func isoDate(_ d: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: d)
    }
}

// MARK: - Days as yyyy-MM-dd (local)

extension SelfTrain {
    static func day(_ d: Date) -> String {
        let c = Calendar.training.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 2026, c.month ?? 1, c.day ?? 1)
    }
    static func date(_ s: String) -> Date? {
        let p = s.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return Calendar.training.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }
    /// 1 = Monday … 7 = Sunday.
    static func weekday(_ d: Date) -> Int {
        let w = Calendar.training.component(.weekday, from: d)     // 1 = Sunday
        return w == 1 ? 7 : w - 1
    }
}

// MARK: - Starters

enum SelfStarters {
    struct Starter: Identifiable {
        let id: String
        let name: String
        let blurb: String
        let days: [(title: String, lifts: [String])]
        var liftCount: String { days.count > 1 ? "\(days.count) days" : "\(days[0].lifts.count) lifts" }
    }

    static func all(for setup: SelfSetup?) -> [Starter] {
        let new = setup?.experience == "new"
        let goal = setup?.goal ?? "general"
        var list: [Starter] = [
            Starter(id: "full", name: "Full Body", blurb: new ? "Goblet squat, DB bench, row, RDL, plank" : "Squat, bench, row, RDL, plank",
                    days: [("Full Body", new ? ["Goblet Squat", "Dumbbell Bench Press", "Seated Cable Row", "Romanian Deadlift", "Plank"]
                                           : ["Back Squat", "Bench Press", "Barbell Row", "Romanian Deadlift", "Plank"])]),
            Starter(id: "push", name: "Push", blurb: "Bench, OHP, incline DB, dips, triceps",
                    days: [("Push", ["Bench Press", "Overhead Press", "Incline Dumbbell Press", "Dip", "Triceps Pushdown"])]),
            Starter(id: "pull", name: "Pull", blurb: "Deadlift, pull-up, row, curls",
                    days: [("Pull", ["Deadlift", "Pull-Up", "Barbell Row", "Dumbbell Curl", "Face Pull"])]),
            Starter(id: "legs", name: "Legs", blurb: "Squat, RDL, split squat, calves",
                    days: [("Legs", ["Back Squat", "Romanian Deadlift", "Bulgarian Split Squat", "Seated Leg Curl", "Standing Calf Raise"])]),
            Starter(id: "ul", name: "Upper / Lower", blurb: "Two days, alternating",
                    days: [("Upper", ["Bench Press", "Barbell Row", "Overhead Press", "Lat Pulldown", "Dumbbell Curl"]),
                           ("Lower", ["Back Squat", "Romanian Deadlift", "Walking Lunge", "Seated Leg Curl", "Standing Calf Raise"])])
        ]
        if goal == "fatLoss" || goal == "general" {
            list.insert(Starter(id: "circuit", name: "Full Body Circuit", blurb: "Goblet squat, push-up, row, swing, carry",
                                days: [("Full Body Circuit", ["Goblet Squat", "Push-Up", "Dumbbell Row", "Kettlebell Swing", "Farmer's Carry"])]), at: 1)
        }
        return list
    }

    /// Which day of a starter to do now: the one not done most recently (Upper / Lower alternates).
    static func nextDay(_ s: Starter, store: AppStore) -> (title: String, lifts: [String]) {
        guard s.days.count > 1 else { return s.days[0] }
        let last = store.workouts.filter { $0.completed }.sorted { $0.date > $1.date }
            .first { w in s.days.contains { $0.title == w.title } }
        guard let last, let i = s.days.firstIndex(where: { $0.title == last.title }) else { return s.days[0] }
        return s.days[(i + 1) % s.days.count]
    }

    @MainActor
    static func drafts(_ lifts: [String]) -> [SelfExerciseDraft] {
        let cat = ExerciseCatalog.shared
        return lifts.map { n in
            let item = cat.items.first { $0.name.caseInsensitiveCompare(n) == .orderedSame }
                ?? cat.search(n, limit: 1).first
            return SelfTrain.shared.draftFor(name: item?.name ?? n, item: item)
        }
    }
}

// MARK: - Scheduling: dated workouts from a routine

extension SelfTrain {
    struct PlannedDay: Identifiable {
        let id = UUID()
        let date: Date
        let week: Int            // 1-based
        let lighter: Bool
        let label: String
        let exercises: [SelfExerciseDraft]
    }

    /// Every dated workout for a routine's schedule. Lighter weeks drop a set and take 15% off;
    /// ramps count only the normal weeks before (so week 5 after a lighter week 4 picks up the climb).
    static func plan(_ r: SelfRoutine, _ s: SelfSchedule, goals: [SelfGoal], store: AppStore) -> [PlannedDay] {
        guard let start = date(s.start), s.weeks > 0, !s.days.isEmpty else { return [] }
        let cal = Calendar.training
        let monday = cal.trainingWeekStart(start)
        let todayStart = cal.startOfDay(for: Date())
        var out: [PlannedDay] = []
        var climbs = 0
        for w in 0..<s.weeks {
            guard let weekStart = cal.date(byAdding: .day, value: 7 * w, to: monday) else { continue }
            let lighter = isLighter(week: w + 1, weekStart: weekStart, s)
            for d in s.days.sorted() {
                guard let day = cal.date(byAdding: .day, value: d - 1, to: weekStart), day >= cal.startOfDay(for: start) else { continue }
                if day < todayStart { continue }                       // the past stays as it was
                let exs = r.exercises.map { ex -> SelfExerciseDraft in
                    var e = applySwap(ex, on: day, s)
                    e = ramped(e, ramp: s.ramps[ex.name] ?? SelfRamp.same, step: climbs, goals: goals, store: store)
                    if lighter { e = lightened(e) }
                    return e
                }
                let label = "Week \(w + 1) of \(s.weeks)" + (lighter ? " · Lighter" : "")
                // Noon local, so the day never slips across midnight in UTC.
                let at = cal.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day
                out.append(PlannedDay(date: at, week: w + 1, lighter: lighter, label: label, exercises: exs))
            }
            if !lighter { climbs += 1 }
        }
        return out
    }

    /// A workout from a routine's lighter week.
    func isLighterWorkout(_ w: Workout) -> Bool {
        guard let r = routine(for: w.id), let s = r.schedule, let start = Self.date(s.start) else { return false }
        let cal = Calendar.training
        let ws = cal.trainingWeekStart(w.date)
        let week = (cal.dateComponents([.day], from: cal.trainingWeekStart(start), to: ws).day ?? 0) / 7 + 1
        return Self.isLighter(week: week, weekStart: ws, s)
    }

    static func isLighter(week: Int, weekStart: Date, _ s: SelfSchedule) -> Bool {
        if s.deloadEvery > 0 && week % s.deloadEvery == 0 { return true }
        return s.lighterWeekOf.contains(day(weekStart))
    }

    static func applySwap(_ e: SelfExerciseDraft, on d: Date, _ s: SelfSchedule) -> SelfExerciseDraft {
        guard let sw = s.swaps.first(where: { $0.from == e.name }), let until = date(sw.until), d < until else { return e }
        var x = e
        x.name = sw.to
        return x
    }

    static func lightened(_ e: SelfExerciseDraft) -> SelfExerciseDraft {
        var x = e
        if x.sets.count > 2 { x.sets.removeLast() }
        x.sets = x.sets.map { s in
            var n = s
            if n.weight > 0 { n.weight = SetTarget.roundToStep(n.weight * 0.85) }
            return n
        }
        return x
    }

    static func ramped(_ e: SelfExerciseDraft, ramp: SelfRamp, step k: Int, goals: [SelfGoal], store: AppStore) -> SelfExerciseDraft {
        guard k > 0 else { return e }
        var x = e
        switch ramp.kind {
        case "weight":
            x.sets = x.sets.map { s in var n = s; if n.weight > 0 { n.weight += ramp.amount * Double(k) }; return n }
        case "reps":
            let r0 = x.sets.first?.reps ?? 8
            let top = max(r0, ramp.repTop)
            let len = top - r0 + 1
            let cycle = k / len, rep = r0 + k % len
            x.sets = x.sets.map { s in
                var n = s
                n.reps = rep
                if n.weight > 0 { n.weight += ramp.amount * Double(cycle) }
                return n
            }
        case "sets":
            let add = k / max(1, ramp.setEvery)
            if let last = x.sets.last, add > 0 {
                x.sets += Array(repeating: last, count: min(add, max(0, 8 - x.sets.count)))
            }
        case "goal":
            let jump = goalJump(for: x.name, ramp: ramp, goals: goals, store: store)
            x.sets = x.sets.map { s in var n = s; if n.weight > 0 { n.weight += jump * Double(k) }; return n }
        default:
            break
        }
        x.sets = x.sets.map { s in var n = s; n.weight = n.weight > 0 ? SetTarget.roundToStep(n.weight) : 0; return n }
        return x
    }

    /// "Toward my goal": the weekly jump that gets the goal's lift there by its date.
    static func goalJump(for name: String, ramp: SelfRamp, goals: [SelfGoal], store: AppStore) -> Double {
        let g = goals.first { $0.id == ramp.goalId } ?? goals.first { $0.doc.exercise == name && $0.archivedAt == nil }
        guard let g else { return ramp.amount }
        let p = GoalMath.progress(g, store: store)
        let weeks = max(1, p.weeksLeft)
        let need = max(0, g.doc.target - p.current) / weeks
        // An est. 1RM jump in lb is about the same jump on a set of 5 / 1.17.
        let perSet = g.doc.kind == "lift" ? need / (1 + 5.0 / 30) : need
        return max(2.5, (perSet / 2.5).rounded(.up) * 2.5)
    }
}

// MARK: - New-block reminder and missed days

extension SelfTrain {
    struct BlockNudge { let routine: SelfRoutine; let weeks: Int }

    /// In the routine's last scheduled week (or after `remindAfter` weeks): time for a new block?
    var blockNudge: BlockNudge? {
        let today = Date()
        for r in routines {
            guard let s = r.schedule, s.remindAfter > 0, let start = Self.date(s.start) else { continue }
            if let snooze = s.snoozedUntil.flatMap(Self.date), today < snooze { continue }
            let weeks = (Calendar.training.dateComponents([.day], from: Calendar.training.trainingWeekStart(start), to: today).day ?? 0) / 7 + 1
            if weeks >= min(s.remindAfter, s.weeks) { return BlockNudge(routine: r, weeks: weeks) }
        }
        return nil
    }

    /// "2 more weeks": the routine runs on with the ramp carried on.
    func extend(_ r: SelfRoutine, weeks more: Int = 2) async {
        guard var s = r.schedule else { return }
        s.weeks += more
        s.snoozedUntil = Self.day(Calendar.training.date(byAdding: .day, value: 7 * more, to: Date()) ?? Date())
        await schedule(r, s)
    }

    /// "New block": a copy with a few lifts swapped for similar ones from the library.
    func newBlockDraft(from r: SelfRoutine) -> [SelfExerciseDraft] {
        var used = Set(r.exercises.map { $0.name.lowercased() })
        return r.exercises.enumerated().map { i, e in
            guard i % 2 == 1, let alt = Self.similar(to: e, avoiding: used) else { return e }
            used.insert(alt.name.lowercased())
            var x = e
            x.name = alt.name
            x.sets = x.sets.map { SelfSetDraft(reps: $0.reps, weight: 0, rpe: 7) }
            return x
        }
    }

    /// A lift that trains the same thing: same muscle group, sharing a word with the name if possible.
    static func similar(to e: SelfExerciseDraft, avoiding: Set<String>) -> APICatalogExercise? {
        let items = ExerciseCatalog.shared.items.filter { !avoiding.contains($0.name.lowercased()) && $0.name.lowercased() != e.name.lowercased() }
        let group = e.muscleGroup.isEmpty ? (ExerciseCatalog.shared.items.first { $0.name == e.name }?.muscleGroup ?? "") : e.muscleGroup
        let words = Set(e.name.lowercased().split(separator: " ").map(String.init)).subtracting(["barbell", "dumbbell", "the", "with", "machine", "cable"])
        let same = items.filter { !group.isEmpty && $0.muscleGroup == group }
        return same.first { x in words.contains { x.name.lowercased().contains($0) } } ?? same.first
    }

    /// A planned day that slipped by (yesterday or the day before, not done, not skipped).
    var missed: Workout? {
        let cal = Calendar.training
        let today = cal.startOfDay(for: Date())
        guard let from = cal.date(byAdding: .day, value: -2, to: today) else { return nil }
        let doneToday = store.workouts.contains { $0.completed && cal.isDateInToday($0.date) }
        if doneToday { return nil }
        return store.workouts
            .filter { !$0.completed && $0.skipped != true && $0.date >= from && $0.date < today && routineOf[$0.id] != nil }
            .filter { w in !w.exercises.contains { $0.sets.contains { $0.loggedReps != nil } } }
            .sorted { $0.date > $1.date }.first
    }

    /// "Shift the rest of the week a day": the missed one goes to today and every later workout
    /// this week moves one day on.
    func shiftWeek(from missed: Workout) {
        let cal = Calendar.training
        let today = cal.startOfDay(for: Date())
        let weekEnd = cal.date(byAdding: .day, value: 7, to: cal.trainingWeekStart(today)) ?? today
        let later = store.workouts.filter { !$0.completed && $0.skipped != true && $0.date >= today && $0.date < weekEnd && $0.id != missed.id }
            .sorted { $0.date > $1.date }
        for w in later {
            if let d = cal.date(byAdding: .day, value: 1, to: w.date) { WorkoutActions.shared.move(w.id, to: d) }
        }
        WorkoutActions.shared.move(missed.id, to: today)
    }
}
