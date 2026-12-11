import SwiftUI
import UIKit
import Combine

// MARK: - Record my workouts (DEVELOPER TOOL — removed before release)
// Every real workout, recorded for Claude to check afterwards (Nov 1, 2026). Nothing changes on the
// Watch: it runs the workout exactly as normal. Alongside, it sends its raw motion every 15 s (the
// same packing as a live session), and the phone keeps the Watch's set events. When the workout ends,
// ONE file goes to the Auto-save folder: "WORKOUT <date> <title>.txt" — the plan, what you logged
// (with times), what the Watch counted per set, its set events, the raw motion at 50 Hz, and the
// camera if "Camera too" is on and the phone was propped up watching you.
// Settings ▸ Apple Watch setup ▸ Motion captures ▸ Record my workouts (on by default).
// While it runs, a small "(live)" file is rewritten in Auto-save every minute and at every set event:
// the plan, what's logged, the Watch's counts and events, and the camera's rough rep count per set —
// so Claude can check mid-workout (from the Mac, once iCloud syncs) when Nick pings (Nov 2, 2026).
// Listening mode for testers (Dec 11, 2026): anyone using the app is asked once for consent
// (RecordingShare.swift); the camera (body points only, no video) is the workout screen's camera
// button, on by default; after each workout they're asked to send it to Nick (default Send, or
// Always send), and it uploads to the server (POST /me/recordings).
//
// Lives in the app folder (added automatically).

@MainActor
final class WorkoutRecorder: ObservableObject {
    static let shared = WorkoutRecorder()
    static let onKey = "bst_record_workouts", cameraKey = "bst_record_workouts_camera"

    static var enabled: Bool { UserDefaults.standard.object(forKey: onKey) as? Bool ?? true }
    static var withCamera: Bool { UserDefaults.standard.object(forKey: cameraKey) as? Bool ?? true }   // on while we gather data

    struct WatchEvent { var t: Double; var kind: String; var reps: Int?; var velocity: Double?; var exerciseId: String?; var setId: String? }

    @Published private(set) var recording: LiveSession?
    @Published private(set) var workoutTitle: String?
    @Published private(set) var lastFile: String?
    @Published private(set) var lastLocal: URL?
    private var workoutId: String?
    private var events: [WatchEvent] = []
    private var lastChunkAt: Date?
    private var keepAlive: Task<Void, Never>?
    private var closing: Task<Void, Never>?
    /// The camera was on at some point in this workout (its body points go in the file).
    private var usedCamera = false
    /// The camera's running for the recording right now.
    private var cameraLive = false
    /// The workout screen's camera button (listening mode): on = the camera watches you while you lift.
    @Published private(set) var cameraOn: Bool = WorkoutRecorder.withCamera
    /// The camera's busy watching you for the recording (set videos wait).
    var cameraInUse: Bool { recording != nil && cameraLive }
    /// Waiting for the one-time consent before the first recording (the workout screen asks).
    @Published var needsConsent = false
    private var pendingStart: (String, String)?
    private var lastLiveWrite = Date.distantPast

    private init() {}

    // MARK: From the workout

    /// A workout opened (LiveSessionController.begin, new workout).
    func start(workoutId wid: String, title: String) {
        guard Self.enabled else { return }
        switch RecordingShare.consent {
        case .declined: return
        case .unknown:
            pendingStart = (wid, title)                   // nothing's recorded until they agree
            needsConsent = true
            return
        case .agreed: break
        }
        if recording != nil {
            if workoutId == wid { return }
            finishNow()                                   // another workout's still open: close it first
        }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HHmmss"
        let s = LiveSession(id: "W " + f.string(from: Date()))     // (no title: that's the gym-block header)
        recording = s
        workoutTitle = title
        workoutId = wid
        events = []
        lastChunkAt = nil
        usedCamera = false; cameraLive = false
        cameraOn = Self.withCamera
        if cameraOn { cameraUp() }
        lastLiveWrite = .distantPast
        sendStart()
        // The Watch app can be relaunched mid-workout (it forgets it was recording): ask again
        // whenever no motion has arrived for 45 s. Starting twice is harmless.
        keepAlive?.cancel()
        keepAlive = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                guard let self, self.recording != nil, self.closing == nil else { return }
                if Date().timeIntervalSince(self.lastChunkAt ?? s.started) > 45 { self.sendStart() }
            }
        }
    }

    // MARK: Consent and the camera button

    /// The consent sheet's answer.
    func consentAnswered(_ agreed: Bool) {
        RecordingShare.consent = agreed ? .agreed : .declined
        needsConsent = false
        if agreed, let p = pendingStart { start(workoutId: p.0, title: p.1) }
        pendingStart = nil
    }

    /// The workout screen's camera button.
    func setCamera(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Self.cameraKey)
        cameraOn = on
        guard recording != nil else { return }
        if on { cameraUp() } else { cameraDown() }
    }

    private func cameraUp() {
        guard !cameraLive else { return }
        MotionCaptureStore.cameraTracking = true          // body points, not just depth
        DepthCamera.shared.start()
        if !usedCamera { DepthCamera.shared.startLiveLog() }   // (turned back on: the log carries on)
        usedCamera = true; cameraLive = true
        UIApplication.shared.isIdleTimerDisabled = true   // the camera stops if the screen locks
    }

    private func cameraDown() {
        guard cameraLive else { return }
        cameraLive = false
        if !PhoneDebugRecorder.shared.armed, !SetupEngine.shared.active { DepthCamera.shared.stop() }
        let keepAwake = UserDefaults.standard.object(forKey: "bst_keep_awake") as? Bool ?? true
        UIApplication.shared.isIdleTimerDisabled = SetVideoRecorder.shared.screenVisible && keepAwake
    }

    /// Seconds of the workout in which the camera saw your wrist (for the "camera helps" reminder).
    private func cameraSeenSeconds() -> Int {
        guard usedCamera else { return 0 }
        var secs = Set<Int>()
        for p in DepthCamera.shared.livePoses where p.ys[0] >= 0 || p.ys[1] >= 0 { secs.insert(Int(p.t)) }
        return secs.count
    }

    private func sendStart() {
        guard let s = recording else { return }
        WatchBridge.shared.sendEvent(["recStart": s.id])
    }

    /// The workout closed (finished, ended, timed out). The Watch sends what's left; the file is
    /// written once that arrives (or after 20 s).
    func finish(workoutId wid: String?) {
        guard let s = recording, closing == nil, wid == nil || wid == workoutId else { return }
        keepAlive?.cancel(); keepAlive = nil
        WatchBridge.shared.sendEvent(["recEnd": s.id])
        closing = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            guard !Task.isCancelled else { return }
            self?.finishNow()
        }
    }

    // MARK: From the Watch

    /// A chunk from the Watch (dbgChunk with our session id). Returns false if it isn't ours.
    @discardableResult
    func ingest(_ m: [String: Any]) -> Bool {
        guard let s = recording, (m["dbgSession"] as? String) == s.id, let data = m["dbgChunk"] as? Data else { return false }
        let seq = m["dbgSeq"] as? Int ?? 0
        guard seq > s.lastSeq else { return true }       // a resend
        s.lastSeq = seq
        lastChunkAt = Date()
        if !data.isEmpty {
            s.chunks.append(.init(start: m["dbgStart"] as? Double ?? 0, hz: m["dbgHz"] as? Double ?? 50, data: data,
                                  att: m["dbgAtt"] as? Data ?? Data()))
        }
        s.wrist = m["dbgWrist"] as? String ?? s.wrist
        s.build = m["dbgBuild"] as? String ?? s.build
        s.analyzer = m["dbgAnalyzer"] as? Int ?? s.analyzer
        if (m["dbgFinal"] as? Int ?? 0) == 1, closing != nil { finishNow(); return true }
        if Date().timeIntervalSince(lastLiveWrite) >= 60 { writeLive() }
        return true
    }

    /// The Watch's own set events, as they reach the phone (WatchBridge.applyLive).
    func watchEvent(_ kind: String, reps: Int? = nil, velocity: Double? = nil, exerciseId: String? = nil, setId: String? = nil) {
        guard recording != nil else { return }
        events.append(WatchEvent(t: Date().timeIntervalSince1970, kind: kind, reps: reps, velocity: velocity,
                                 exerciseId: exerciseId, setId: setId))
        // A moment later (the set's log lands in the store first), refresh the live file.
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            self?.writeLive()
        }
    }

    /// The small live file: header + the workout section (no raw motion), rewritten in place.
    private func writeLive() {
        guard let s = recording, closing == nil else { return }
        lastLiveWrite = Date()
        let t0 = s.chunks.first?.start ?? s.started.timeIntervalSince1970
        let iso = ISO8601DateFormatter()
        var lines = ["BST-WORKOUT-LIVE | session \(s.id) | updated \(iso.string(from: Date())) | watchBuild=\(s.build) analyzer=\(s.analyzer) | wrist=\(s.wrist)",
                     String(format: "t0=%.3f (s since 1970) | Watch chunks=%d | camera frames=%d", t0, s.chunks.count,
                            usedCamera ? DepthCamera.shared.livePoses.count : 0),
                     DepthCamera.shared.liveCheck]
        lines += workoutSection(AppStore.shared.workouts.first { $0.id == workoutId }, t0: t0)
        _ = MotionCaptureStore.shared.writeFile(named: liveName(s), text: lines.joined(separator: "\n"))
    }

    private func liveName(_ s: LiveSession) -> String {
        "WORKOUT \(s.id.dropFirst(2)) \((workoutTitle ?? "workout").replacingOccurrences(of: "/", with: "-")) (live).txt"
    }

    // MARK: Camera, per set (rough: from your Start set to the log)

    private func setStartBefore(_ logged: Date?) -> Date? {
        guard let logged else { return nil }
        let t = logged.timeIntervalSince1970
        return events.last(where: { $0.kind == "startSet" && $0.t < t }).map { Date(timeIntervalSince1970: $0.t) }
    }

    private func cameraReps(_ logged: Date?, exercise: String) -> String {
        guard usedCamera, let end = logged, let start = setStartBefore(logged) else { return "-" }
        let a = start.timeIntervalSince1970, b = end.timeIntervalSince1970
        let poses = DepthCamera.shared.livePoses.filter { $0.t >= a && $0.t <= b }
        guard poses.count >= 15 else { return "unseen" }
        let w = recording?.wrist == "right" ? 1 : 0
        let seen = poses.filter { $0.ys[w] >= 0 }.count, other = poses.filter { $0.ys[1 - w] >= 0 }.count
        let n = exercise.lowercased()
        // Lifts that start at the top and go down first (Dec 11, 2026: every lift is recorded, not just
        // the big three, so the rough camera count knows more than squat and bench).
        let downWords = ["bench", "squat", "lunge", "split", "dip", "push-up", "pushup", "leg press", "hack",
                         "chest press", "floor press", "larsen", "spoto", "step-down", "pistol", "goblet"]
        let down = downWords.contains { n.contains($0) } || (n.contains("press") && n.contains("incline"))
        return String(GymCoach.countReps(poses, wrist: seen * 2 >= other ? w : 1 - w, downFirst: down))
    }

    // MARK: The file

    private func finishNow() {
        closing?.cancel(); closing = nil
        keepAlive?.cancel(); keepAlive = nil
        guard let s = recording else { return }
        s.ended = true
        let workout = AppStore.shared.workouts.first { $0.id == workoutId }
        var text = s.text(poses: usedCamera ? DepthCamera.shared.livePoses : [],
                          plates: usedCamera ? DepthCamera.shared.livePlates : [], fullRate: true)
        text = insert(workoutSection(workout, t0: s.chunks.first?.start ?? s.started.timeIntervalSince1970), into: text)
        let seen = cameraSeenSeconds()
        cameraDown()
        if usedCamera { DepthCamera.shared.stopLiveLog() }
        _ = MotionCaptureStore.shared.writeFile(named: liveName(s),
                                                text: "ENDED — the full recording is “WORKOUT \(s.id.dropFirst(2)) …” in this folder.")
        let safe = (workoutTitle ?? "workout").replacingOccurrences(of: "/", with: "-")
        let name = "WORKOUT \(s.id.dropFirst(2)) \(safe).txt"
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WorkoutRecordings", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let local = dir.appendingPathComponent(name)
        try? Data(text.utf8).write(to: local, options: .atomic)
        lastLocal = local
        let kb = text.utf8.count / 1024
        if MotionCaptureStore.shared.writeFile(named: name, text: text) {
            lastFile = "Saved “\(name)” to Auto-save (\(kb) KB, \(s.chunks.count) Watch chunks)."
        } else {
            lastFile = "“\(name)” is on the phone (\(kb) KB, \(s.chunks.count) Watch chunks)."
        }
        // Send it to Nick: asked after the workout (or sent straight away with Always send).
        let logged = workout?.exercises.flatMap { $0.sets }.filter { $0.loggedReps != nil }.count ?? 0
        RecordingShare.shared.finished(RecordingShare.Item(
            file: name, workoutId: workoutId ?? "", title: workoutTitle ?? "Workout",
            minutes: max(1, Int(Date().timeIntervalSince(s.started) / 60)), setsLogged: logged,
            watchChunks: s.chunks.count, cameraOn: usedCamera, cameraSeenSec: seen))
        recording = nil
        workoutTitle = nil
        workoutId = nil
        events = []
    }

    /// The workout section goes right after the header lines (before the Watch's samples).
    private func insert(_ section: [String], into text: String) -> String {
        var lines = text.components(separatedBy: "\n")
        let at = min(3, lines.count)                     // header, t0 line, camera check
        lines.insert(contentsOf: section, at: at)
        return lines.joined(separator: "\n")
    }

    private func workoutSection(_ w: Workout?, t0: Double) -> [String] {
        func ts(_ d: Date?) -> String { d.map { String(format: "%.1f", $0.timeIntervalSince1970 - t0) } ?? "-" }
        func num(_ v: Double?) -> String {
            guard let v else { return "-" }
            return v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
        }
        var out: [String] = []
        guard let w else { return ["workout: (not found on the phone)"] }
        out.append("workout: \(w.title) | id=\(w.id) | planned \(w.dateLabel) | completed=\(w.completed) | camera=\(usedCamera ? "on" : "off")")
        out.append("sets (s from t0): exercise,set,targetReps,targetWeight,targetRpe,percent,amrap,loggedReps,loggedWeight,rpe,loggedAt,watchReps,watchStart,watchEnd,watchAuto,watchMeanV,startSetAt,cameraReps(rough)")
        for ex in w.exercises {
            for (i, st) in ex.sets.enumerated() {
                let m = SetMotionStore.shared.raw(workoutId: w.id, setId: st.id)
                let mv = m.map { $0.reps.map { String(format: "%.2f", $0.meanVelocity) }.joined(separator: " ") } ?? "-"
                out.append([ex.name.replacingOccurrences(of: ",", with: " "), String(i + 1), String(st.targetReps), num(st.targetWeight),
                            num(st.targetRpe), num(st.percent), st.amrap == true ? "amrap" : "",
                            st.loggedReps.map { String($0) } ?? "-", num(st.loggedWeight), num(st.rpe), ts(st.loggedAt),
                            m.map { String($0.repCount) } ?? "-", ts(m?.start), ts(m?.end),
                            m.map { $0.autoDetected ? "auto" : "manual" } ?? "-", mv,
                            ts(setStartBefore(st.loggedAt)), cameraReps(st.loggedAt, exercise: ex.name)].joined(separator: ","))
            }
        }
        let names = Dictionary(w.exercises.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        out.append("watch set events (phone clock, s from t0): t,kind,reps,meanV,exercise,setId")
        for e in events {
            out.append([String(format: "%.1f", e.t - t0), e.kind, e.reps.map { String($0) } ?? "-",
                        e.velocity.map { String(format: "%.2f", $0) } ?? "-",
                        e.exerciseId.flatMap { names[$0] }?.replacingOccurrences(of: ",", with: " ") ?? "-",
                        e.setId ?? "-"].joined(separator: ","))
        }
        return out
    }
}

// MARK: - The card (Motion captures)

struct WorkoutRecordCard: View {
    @ObservedObject private var rec = WorkoutRecorder.shared
    @AppStorage(WorkoutRecorder.onKey) private var on = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Record my workouts").font(BrandFont.body(16, .heavy)).foregroundColor(Brand.text)
                Spacer()
                Toggle("", isOn: $on).labelsHidden().tint(Brand.volt)
            }
            Text("Every workout saves one file to Auto-save for Claude: the plan, what you logged, what the Watch counted, and its raw motion. The Watch works exactly as normal.")
                .font(BrandFont.body(12)).foregroundColor(Brand.mute).fixedSize(horizontal: false, vertical: true)
            Toggle(isOn: Binding(get: { rec.cameraOn }, set: { rec.setCamera($0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Camera too").font(BrandFont.body(13, .semibold)).foregroundColor(Brand.text)
                    Text("Same as the camera button on the workout screen. Body points only, no video saved.")
                        .font(BrandFont.body(11)).foregroundColor(Brand.mute).fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(Brand.volt)
            .disabled(!on)
            RecordingShareSettings()
            if let t = rec.workoutTitle {
                HStack(spacing: 6) {
                    Circle().fill(Color.red).frame(width: 8, height: 8)
                    Text("Recording · \(t) · \(rec.recording?.chunks.count ?? 0) Watch chunks")
                        .font(BrandFont.body(12, .heavy)).foregroundColor(Brand.text)
                }
            }
            if let f = rec.lastFile {
                Text(f).font(BrandFont.body(11, .semibold)).foregroundColor(Brand.voltText).fixedSize(horizontal: false, vertical: true)
            }
            if let url = rec.lastLocal {
                ShareLink(item: url) { Text("Share the last file").font(BrandFont.body(13, .heavy)).foregroundColor(Brand.voltText) }
            }
        }
        .padding(14)
        .background(Brand.card)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Brand.line, lineWidth: 1))
    }
}
