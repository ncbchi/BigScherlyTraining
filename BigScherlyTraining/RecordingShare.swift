import SwiftUI
import Combine

// MARK: - Sending workout recordings to Nick (listening mode, Dec 11, 2026)
// Testers log their workouts as normal while the Watch (motion + heart rate) and the camera (body
// points only — no video is saved) record quietly (WorkoutRecorder). Once, before the first
// recording, they're asked to agree (ConsentSheet). After each workout they're asked whether to send
// it to Nick — Send is the default, and "Always send" stops the question (SendRecordingSheet). If the
// camera barely saw them, the sheet says camera footage of each lift is especially helpful.
// Sent files upload to the server (POST /me/recordings, deflate-compressed text) and are deleted
// from the phone once the server has them; a failed upload (offline, or a server without the
// endpoint yet) stays queued and retries when the app opens.
//
// Lives in the app folder (added automatically).

@MainActor
final class RecordingShare: ObservableObject {
    static let shared = RecordingShare()

    enum Consent: String { case unknown, agreed, declined }
    static let consentKey = "bst_rec_consent", alwaysKey = "bst_rec_always_send", queueKey = "bst_rec_upload_queue"

    static var consent: Consent {
        get { Consent(rawValue: UserDefaults.standard.string(forKey: consentKey) ?? "") ?? .unknown }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: consentKey) }
    }
    static var alwaysSend: Bool {
        get { UserDefaults.standard.bool(forKey: alwaysKey) }
        set { UserDefaults.standard.set(newValue, forKey: alwaysKey) }
    }

    /// One finished workout recording.
    struct Item: Codable, Identifiable, Equatable {
        var file: String                  // in Application Support/WorkoutRecordings
        var workoutId: String
        var title: String
        var minutes: Int
        var setsLogged: Int
        var watchChunks: Int
        var cameraOn: Bool
        var cameraSeenSec: Int
        var id: String { file }
        /// The camera barely saw you (or was off): worth a reminder.
        var cameraThin: Bool { !cameraOn || cameraSeenSec < max(60, minutes * 60 / 5) }
    }

    /// The question waiting to be asked (shown once no workout card is on screen).
    @Published var asking: Item?
    @Published private(set) var lastSent: String?
    private var uploading = false

    private init() {}

    static var folder: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WorkoutRecordings", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: After a workout

    func finished(_ item: Item) {
        if Self.alwaysSend { send(item) } else { asking = item }
    }

    /// The sheet's Send.
    func send(_ item: Item, always: Bool = false) {
        if always { Self.alwaysSend = true }
        asking = nil
        var q = queue
        if !q.contains(where: { $0.file == item.file }) { q.append(item) }
        queue = q
        Task { await flush() }
    }

    /// The sheet's Don't send: the recording is deleted from the phone.
    func discard(_ item: Item) {
        asking = nil
        try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(item.file))
    }

    // MARK: Uploads

    private var queue: [Item] {
        get {
            guard let d = UserDefaults.standard.data(forKey: Self.queueKey),
                  let q = try? JSONDecoder().decode([Item].self, from: d) else { return [] }
            return q
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: Self.queueKey) }
    }

    var pendingCount: Int { queue.count }

    /// Upload whatever's waiting (after a workout, and whenever the app comes to the front).
    func flush() async {
        guard !uploading, AppStore.shared.isLoggedIn else { return }
        uploading = true
        defer { uploading = false }
        for item in queue {
            let url = Self.folder.appendingPathComponent(item.file)
            guard let text = try? Data(contentsOf: url) else {
                queue = queue.filter { $0.file != item.file }       // gone (deleted): nothing to send
                continue
            }
            do {
                try await APIClient.shared.uploadRecording(item, text: text)
                queue = queue.filter { $0.file != item.file }
                try? FileManager.default.removeItem(at: url)
                lastSent = "Sent “\(item.title)” to Nick."
            } catch {
                return                                              // offline or not ready: try again later
            }
        }
    }
}

// MARK: - Upload (server 2.8.0: POST /me/recordings)

extension APIClient {
    /// The recording, deflate-compressed (NSData .zlib = raw DEFLATE), with what it is in the query.
    func uploadRecording(_ item: RecordingShare.Item, text: Data) async throws {
        var c = URLComponents(string: APIConfig.baseURL + "/me/recordings")!
        c.queryItems = [
            URLQueryItem(name: "file", value: item.file), URLQueryItem(name: "workoutId", value: item.workoutId),
            URLQueryItem(name: "title", value: item.title), URLQueryItem(name: "minutes", value: String(item.minutes)),
            URLQueryItem(name: "sets", value: String(item.setsLogged)), URLQueryItem(name: "watchChunks", value: String(item.watchChunks)),
            URLQueryItem(name: "camera", value: item.cameraOn ? "1" : "0"), URLQueryItem(name: "cameraSeen", value: String(item.cameraSeenSec)),
            URLQueryItem(name: "size", value: String(text.count)),
        ]
        var req = URLRequest(url: c.url!)
        req.httpMethod = "POST"
        req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        req.setValue("deflate", forHTTPHeaderField: "X-BST-Compression")
        if let token = token(for: "/me") { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let body: Data = (try? (text as NSData).compressed(using: .zlib)).map { $0 as Data } ?? text
        if body.count == text.count { req.setValue("none", forHTTPHeaderField: "X-BST-Compression") }
        req.timeoutInterval = 120
        let (_, resp) = try await URLSession.shared.upload(for: req, from: body)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw HTTPStatusError(status: (resp as? HTTPURLResponse)?.statusCode ?? 0)
        }
    }
}

// MARK: - Consent (once, before the first recording)

struct RecordingConsentSheet: View {
    @ObservedObject private var rec = WorkoutRecorder.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: "waveform.path.ecg").font(.system(size: 30, weight: .bold)).foregroundColor(Brand.voltText)
                Text("Help us build Watch tracking").font(BrandFont.body(24, .heavy)).foregroundColor(Brand.text)
                Text("We're teaching the Apple Watch to count reps and measure bar speed. Your workouts can help.")
                    .font(BrandFont.body(15)).foregroundColor(Brand.text).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 10) {
                    row("applewatch", "Your Watch's motion and heart rate while you work out")
                    row("figure.strengthtraining.traditional", "Your body's position from the phone's camera: tracked points only, no video is saved. You can turn the camera off with the camera button on the workout screen.")
                    row("list.bullet", "The sets you log")
                }
                Text("After each workout you choose whether to send it to Nick at Big Scherly Training. Only he sees it, and only to improve tracking. You can stop recording any time in Settings, or ask Nick to delete your data.")
                    .font(BrandFont.body(13)).foregroundColor(Brand.mute).fixedSize(horizontal: false, vertical: true)
                Button { rec.consentAnswered(true) } label: {
                    Text("Agree and record").font(BrandFont.body(16, .heavy)).foregroundColor(Brand.onVolt)
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Brand.volt))
                }
                .buttonStyle(.plain)
                Button { rec.consentAnswered(false) } label: {
                    Text("Not now").font(BrandFont.body(15, .semibold)).foregroundColor(Brand.mute)
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                .buttonStyle(.plain)
            }
            .padding(22)
        }
        .sheetFitsScrollContent()            // a card as tall as what's in it (Dec 11, 2026)
        .background(Brand.bg.ignoresSafeArea())
        .interactiveDismissDisabled()
    }

    private func row(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).font(.system(size: 15, weight: .bold)).foregroundColor(Brand.voltText).frame(width: 22)
            Text(text).font(BrandFont.body(14)).foregroundColor(Brand.text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - After a workout: send it?

struct SendRecordingSheet: View {
    let item: RecordingShare.Item
    @State private var always = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Send this workout to Nick?").font(BrandFont.body(22, .heavy)).foregroundColor(Brand.text)
            Text("\(item.title) · \(item.minutes) min · \(item.setsLogged) set\(item.setsLogged == 1 ? "" : "s") logged")
                .font(BrandFont.body(14, .semibold)).foregroundColor(Brand.mute)
            Text("Your Watch and camera data from this workout helps teach the Watch to track lifts.")
                .font(BrandFont.body(14)).foregroundColor(Brand.text).fixedSize(horizontal: false, vertical: true)
            if item.cameraThin {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "video.fill").font(.system(size: 15, weight: .bold)).foregroundColor(Brand.voltText)
                    Text(item.cameraOn
                         ? "Camera footage of each lift is especially helpful. The camera barely saw you this time; next time, prop your phone so it can see you while you lift."
                         : "Camera footage of each lift is especially helpful. Next time, turn on the camera button on the workout screen and prop your phone so it can see you.")
                        .font(BrandFont.body(13, .semibold)).foregroundColor(Brand.text).fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(Brand.card))
            }
            Toggle(isOn: $always) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Always send").font(BrandFont.body(15, .semibold)).foregroundColor(Brand.text)
                    Text("Don't ask after workouts").font(BrandFont.body(12)).foregroundColor(Brand.mute)
                }
            }
            .tint(Brand.volt)
            Button { RecordingShare.shared.send(item, always: always) } label: {
                Text("Send").font(BrandFont.body(16, .heavy)).foregroundColor(Brand.onVolt)
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Brand.volt))
            }
            .buttonStyle(.plain)
            Button { RecordingShare.shared.discard(item) } label: {
                Text("Don't send").font(BrandFont.body(15, .semibold)).foregroundColor(Brand.mute)
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.plain)
        }
        .padding(22)
        .background(Brand.bg.ignoresSafeArea())
        .sheetFitsContent()                  // a card as tall as what's in it (Dec 11, 2026)
        .interactiveDismissDisabled()
    }
}

// MARK: - Settings (Motion captures): the same choices, changeable

struct RecordingShareSettings: View {
    @ObservedObject private var share = RecordingShare.shared
    @State private var consent = RecordingShare.consent
    @State private var always = RecordingShare.alwaysSend

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(get: { consent == .agreed }, set: { v in
                consent = v ? .agreed : .declined; RecordingShare.consent = consent
            })) {
                Text("Help build Watch tracking").font(BrandFont.body(13, .semibold)).foregroundColor(Brand.text)
            }
            .tint(Brand.volt)
            Toggle(isOn: Binding(get: { always }, set: { v in always = v; RecordingShare.alwaysSend = v })) {
                Text("Always send to Nick after workouts").font(BrandFont.body(13, .semibold)).foregroundColor(Brand.text)
            }
            .tint(Brand.volt)
            .disabled(consent != .agreed)
            if share.pendingCount > 0 {
                Text("\(share.pendingCount) waiting to upload").font(BrandFont.body(11)).foregroundColor(Brand.mute)
            }
            if let s = share.lastSent { Text(s).font(BrandFont.body(11, .semibold)).foregroundColor(Brand.voltText) }
        }
    }
}
