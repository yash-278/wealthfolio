import SwiftUI
import Observation

@MainActor @Observable final class AppModel {
    let engine = Engine.shared
    var ready = false
    var loaded = false
    var startupError: String?
    var error: String?
    var accounts: [Record] = []
    var valuation: JSONValue = .null
    var history: [JSONValue] = []
    var dashboardPoints: [DashboardPoint] = []
    var holdings: [Record] = []
    var settings: JSONValue = .null
    var sync: JSONValue = .null
    var syncing = false
    var syncError: String?
    var revision = 0
    var hideBalances = UserDefaults.standard.bool(forKey: "hideBalances") {
        didSet { UserDefaults.standard.set(hideBalances, forKey: "hideBalances") }
    }
    // Navigation shared across tabs: Today links into Plan and Portfolio, and the add flow opens from anywhere.
    var tab = AppTab.today
    var portfolioSection = "Holdings"
    var adding: AddRequest?
    // Screens with their own bottom actions hide the tab bar while they are open.
    var barHidden = false
    var captureReviews = 0
    // When the user last left the app. Today measures change from here.
    private(set) var previousVisit = UserDefaults.standard.object(forKey: "native.lastVisit") as? Date
    func sceneChanged(active: Bool) {
        let stored = UserDefaults.standard.object(forKey: "native.lastVisit") as? Date
        // A short hop to another app is the same visit.
        if active, let stored, Date.now.timeIntervalSince(stored) > 4 * 3600 { previousVisit = stored }
        if active { Task { await bringUpToDate() } }
        if !active { UserDefaults.standard.set(Date.now, forKey: "native.lastVisit") }
    }
    var currency: String { settings["baseCurrency"].text }
    var connected: Bool { sync["connection"] != .null }
    private var refreshing = false
    private var starting = false
    private let all: JSONValue = .object(["filter": .object(["type": .string("all")]), "includeAccounts": .bool(true)])

    // Set while holdings or valuations cannot be computed. The app still opens; Today offers a rebuild.
    var calculationIssue: String?
    private var lastUpdateRequest = Date.distantPast
    private var updatedOn = ""

    func start() async {
        guard !ready && !starting else { return }
        starting = true
        defer { starting = false }
        do { try await engine.open(); ready = true; await refresh(); await bringUpToDate() }
        catch { startupError = error.localizedDescription }
    }
    // The engine values accounts one at a time as entries arrive, and refuses to total them unless every account
    // reaches the same day. A full update brings them level, so run one per launch and again when the day changes.
    func bringUpToDate(force: Bool = false) async {
        let today = String(ISO8601DateFormatter().string(from: .now).prefix(10))
        guard ready, force || today != updatedOn, Date.now.timeIntervalSince(lastUpdateRequest) > 30 else { return }
        lastUpdateRequest = .now
        // These endpoints reject an absent body, so send an empty object. Accepted is not finished:
        // the change feed triggers the refresh once the job lands.
        if (try? await engine.request("/api/v1/portfolio/update", method: "POST", body: .object([:]))) != nil { updatedOn = today }
    }
    func rebuild() async {
        lastUpdateRequest = .now
        do { _ = try await engine.request("/api/v1/portfolio/recalculate", method: "POST", body: .object([:])) } catch { self.error = error.localizedDescription }
    }
    func refresh() async {
        guard ready, !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        // Identity first: without settings and accounts there is nothing to show.
        do {
            accounts = try await engine.request("/api/v1/accounts").values.map(Record.init)
            settings = try await engine.request("/api/v1/settings")
        } catch { self.error = error.localizedDescription; return }
        // Figures next, each on its own. One failed calculation must never keep the app from opening.
        var issue: String?
        do { valuation = try await engine.request("/api/v1/valuations/current/query", method: "POST", body: all) } catch { issue = error.localizedDescription }
        do { holdings = try await engine.request("/api/v1/holdings/list/query", method: "POST", body: all).values.map(Record.init) } catch { issue = error.localizedDescription }
        do { history = try await engine.request("/api/v1/valuations/history/query", method: "POST", body: all).values } catch { issue = error.localizedDescription }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(identifier: settings["timezone"].text) ?? .current
        formatter.dateFormat = "yyyy-MM-dd"
        dashboardPoints = history.compactMap { row in
            guard let date = formatter.date(from: row["valuationDate"].text), let value = row["totalValueBase"].decimal else { return nil }
            return DashboardPoint(date: date, value: value)
        }.sorted { $0.date < $1.date }
        sync = (try? await engine.request("/native/sync/status")) ?? sync
        captureReviews = (try? await engine.request("/api/v1/capture-reviews").values.count) ?? 0
        calculationIssue = issue
        loaded = true
        revision += 1
        // Usually accounts valued to different days. Ask for an update; the change feed reloads when it lands.
        if issue != nil { await bringUpToDate(force: true) }
    }
    func synchronize() async {
        guard ready, !syncing else { return }
        syncing = true
        defer { syncing = false }
        do {
            sync = try await engine.request("/native/sync/status")
            if connected && !sync["connection"]["paused"].flag {
                sync = try await engine.request("/native/sync/run", method: "POST")
                syncError = nil
                await refresh()
            }
        } catch { self.syncError = error.localizedDescription }
    }
    func mutate(_ path: String, method: String = "POST", body: JSONValue = .null) async throws -> JSONValue {
        let result = try await engine.request(path, method: method, body: body)
        await refresh()
        Task { await synchronize() }
        return result
    }
}

enum AppTab: Hashable { case today, portfolio, plan, ask }

struct AddRequest: Identifiable {
    let id = UUID()
    var intent: AddIntent?
    var holding: Record?
}
