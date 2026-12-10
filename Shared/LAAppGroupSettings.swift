// LoopFollow
// LAAppGroupSettings.swift

import Foundation

// MARK: - Slot option enum

/// One displayable metric that can occupy a slot in the Live Activity 2×2 grid.
///
/// - `.none` is the empty/blank state — leaves the slot visually empty.
/// - Optional cases (isOptional == true) may display "—" for Dexcom-only users
///   whose setup does not provide that metric.
/// - All values are read from GlucoseSnapshot at render time inside the widget
///   extension; no additional App Group reads are required per slot.
enum LiveActivitySlotOption: String, CaseIterable, Codable {
    // Core glucose
    case none
    case delta
    case projectedBG
    case minMax
    // Loop metrics
    case iob
    case cob
    case recBolus
    case autosens
    case tdd
    // Pump / device
    case basal
    case pump
    case pumpBattery
    case battery
    case target
    case isf
    case carbRatio
    // Ages
    case sage
    case cage
    case iage
    // Other
    case carbsToday
    case override
    case profile

    /// Human-readable label shown in the slot picker in Settings.
    var displayName: String {
        switch self {
        case .none: "Empty"
        case .delta: "Delta"
        case .projectedBG: "Projected BG"
        case .minMax: "Min/Max"
        case .iob: "IOB"
        case .cob: "COB"
        case .recBolus: "Rec. Bolus"
        case .autosens: "Autosens"
        case .tdd: "TDD"
        case .basal: "Basal"
        case .pump: "Pump"
        case .pumpBattery: "Pump Battery"
        case .battery: "Battery"
        case .target: "Target"
        case .isf: "ISF"
        case .carbRatio: "CR"
        case .sage: "SAGE"
        case .cage: "CAGE"
        case .iage: "IAGE"
        case .carbsToday: "Carbs today"
        case .override: "Override"
        case .profile: "Profile"
        }
    }

    /// Short label used inside the MetricBlock on the Live Activity card.
    var gridLabel: String {
        switch self {
        case .none: ""
        case .delta: "Delta"
        case .projectedBG: "Proj"
        case .minMax: "Min/Max"
        case .iob: "IOB"
        case .cob: "COB"
        case .recBolus: "Rec."
        case .autosens: "Sens"
        case .tdd: "TDD"
        case .basal: "Basal"
        case .pump: "Pump"
        case .pumpBattery: "Pump%"
        case .battery: "Bat."
        case .target: "Target"
        case .isf: "ISF"
        case .carbRatio: "CR"
        case .sage: "SAGE"
        case .cage: "CAGE"
        case .iage: "IAGE"
        case .carbsToday: "Carbs"
        case .override: "Ovrd"
        case .profile: "Prof"
        }
    }

    /// True when the value is a glucose measurement and should be followed by
    /// the user's preferred unit label (mg/dL or mmol/L) in compact displays.
    var isGlucoseUnit: Bool {
        switch self {
        case .projectedBG, .delta, .minMax, .target, .isf: return true
        default: return false
        }
    }

    /// Options selectable for the lock-screen 2×2 grid. The active override is
    /// excluded — the card has a dedicated override/temp-target countdown row.
    /// It remains selectable for the single CarPlay/Watch slot, which has no
    /// such row.
    static var gridCases: [LiveActivitySlotOption] {
        allCases.filter { $0 != .override }
    }

    /// True when the underlying value may be nil (e.g. Dexcom-only users who have
    /// no Loop data). The widget renders "—" in those cases.
    var isOptional: Bool {
        switch self {
        case .none, .delta: false
        default: true
        }
    }
}

// MARK: - Default slot assignments

enum LiveActivitySlotDefaults {
    /// Top-left slot
    static let slot1: LiveActivitySlotOption = .iob
    /// Bottom-left slot
    static let slot2: LiveActivitySlotOption = .cob
    /// Top-right slot
    static let slot3: LiveActivitySlotOption = .projectedBG
    /// Bottom-right slot — intentionally empty until the user configures it
    static let slot4: LiveActivitySlotOption = .none
    /// Small widget (CarPlay / Watch Smart Stack) right slot
    static let smallWidgetSlot: LiveActivitySlotOption = .projectedBG

    static var all: [LiveActivitySlotOption] {
        [slot1, slot2, slot3, slot4]
    }
}

// MARK: - App Group settings

/// Minimal App Group settings needed by the Live Activity UI.
///
/// We keep this separate from Storage.shared to avoid target-coupling and
/// ensure the widget extension reads the same values as the app.
enum LAAppGroupSettings {
    private enum Keys {
        static let lowLineMgdl = "la.lowLine.mgdl"
        static let highLineMgdl = "la.highLine.mgdl"
        static let slots = "la.slots"
        static let smallWidgetSlot = "la.smallWidgetSlot"
        static let displayName = "la.displayName"
        static let showDisplayName = "la.showDisplayName"
    }

    private static var defaults: UserDefaults? {
        UserDefaults(suiteName: AppGroupID.current())
    }

    // MARK: - Thresholds (Write)

    static func setThresholds(lowMgdl: Double, highMgdl: Double) {
        defaults?.set(lowMgdl, forKey: Keys.lowLineMgdl)
        defaults?.set(highMgdl, forKey: Keys.highLineMgdl)
    }

    // MARK: - Thresholds (Read)

    static func thresholdsMgdl(fallbackLow: Double = 70, fallbackHigh: Double = 180) -> (low: Double, high: Double) {
        let low = defaults?.object(forKey: Keys.lowLineMgdl) as? Double ?? fallbackLow
        let high = defaults?.object(forKey: Keys.highLineMgdl) as? Double ?? fallbackHigh
        return (low, high)
    }

    // MARK: - Slot configuration (Write)

    /// Persists a 4-slot configuration to the App Group container.
    /// - Parameter slots: Array of exactly 4 `LiveActivitySlotOption` values;
    ///   extra elements are ignored, missing elements are filled with `.none`.
    static func setSlots(_ slots: [LiveActivitySlotOption]) {
        let raw = slots.prefix(4).map(\.rawValue)
        defaults?.set(raw, forKey: Keys.slots)
    }

    // MARK: - Slot configuration (Read)

    /// Returns the current 4-slot configuration, falling back to defaults
    /// if no configuration has been saved yet.
    static func slots() -> [LiveActivitySlotOption] {
        guard let raw = defaults?.stringArray(forKey: Keys.slots), raw.count == 4 else {
            return LiveActivitySlotDefaults.all
        }
        // .override is no longer a grid option (the card has a dedicated
        // override/temp-target row); selections stored by older versions
        // render as empty cells.
        return raw.map { LiveActivitySlotOption(rawValue: $0) ?? .none }
            .map { $0 == .override ? .none : $0 }
    }

    // MARK: - Small widget slot (Write)

    static func setSmallWidgetSlot(_ slot: LiveActivitySlotOption) {
        defaults?.set(slot.rawValue, forKey: Keys.smallWidgetSlot)
    }

    // MARK: - Small widget slot (Read)

    static func smallWidgetSlot() -> LiveActivitySlotOption {
        guard let raw = defaults?.string(forKey: Keys.smallWidgetSlot) else {
            return LiveActivitySlotDefaults.smallWidgetSlot
        }
        return LiveActivitySlotOption(rawValue: raw) ?? LiveActivitySlotDefaults.smallWidgetSlot
    }

    // MARK: - Display Name

    static func setDisplayName(_ name: String, show: Bool) {
        defaults?.set(name, forKey: Keys.displayName)
        defaults?.set(show, forKey: Keys.showDisplayName)
    }

    static func displayName() -> String {
        defaults?.string(forKey: Keys.displayName) ?? "LoopFollow"
    }

    static func showDisplayName() -> Bool {
        defaults?.bool(forKey: Keys.showDisplayName) ?? false
    }
}

// MARK: - Home screen widget data

/// One glucose reading for the home screen widget graph (mg/dL, Unix seconds).
struct HomeWidgetReading: Codable, Equatable {
    let date: TimeInterval
    let mgdl: Double
}

/// What the app hands the home screen / lock screen widget through the App Group.
/// Readings are oldest first and cover roughly the last 6 hours.
struct HomeWidgetData: Codable, Equatable {
    let readings: [HomeWidgetReading]
    /// Dexcom / Nightscout direction code of the newest reading, e.g. "FortyFiveUp".
    let trendCode: String?
    /// Change from the previous reading, in mg/dL.
    let deltaMgdl: Double
    /// GlucoseSnapshot.Unit raw value ("mgdl" or "mmol").
    let unit: String

    var latest: HomeWidgetReading? { readings.last }
}

/// Atomic JSON file in the App Group container, shared by the app (writer) and
/// the widget extension (reader).
enum HomeWidgetStore {
    /// WidgetKit kind of the home screen glucose widget.
    static let widgetKind = "LoopFollowGlucoseWidget"
    private static let fileName = "home_widget_glucose.json"

    private static func fileURL() -> URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: AppGroupID.current())?
            .appendingPathComponent(fileName, isDirectory: false)
    }

    static func save(_ data: HomeWidgetData) {
        guard let url = fileURL(), let encoded = try? JSONEncoder().encode(data) else { return }
        try? encoded.write(to: url, options: [.atomic])
    }

    static func load() -> HomeWidgetData? {
        guard let url = fileURL(), let raw = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(HomeWidgetData.self, from: raw)
    }
}

// MARK: - Home screen widget: fetching on its own

/// Where the widget can fetch readings itself when the app hasn't handed it a
/// fresh one (iOS limits how often a backgrounded app may redraw a widget).
/// Written by the app into the App Group; read by the widget extension.
struct HomeWidgetSource: Codable, Equatable {
    var nightscoutURL: String
    var nightscoutToken: String
    var dexcomUsername: String
    var dexcomPassword: String
    /// "US" or anything else for outside the US, as in Storage.shareServer.
    var dexcomServer: String

    private static let key = "homeWidgetSource"
    private static var defaults: UserDefaults? { UserDefaults(suiteName: AppGroupID.current()) }

    static func save(_ source: HomeWidgetSource) {
        guard let data = try? JSONEncoder().encode(source) else { return }
        if defaults?.data(forKey: key) != data { defaults?.set(data, forKey: key) }
    }

    static func load() -> HomeWidgetSource? {
        guard let data = defaults?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(HomeWidgetSource.self, from: data)
    }
}

/// The widget's own fetch: the last 6 hours from Nightscout, or else Dexcom Share.
enum HomeWidgetFetcher {
    private static let window: TimeInterval = 6 * 60 * 60

    /// Fetches, saves to the App Group and returns the new data; nil on any failure.
    static func fetch(_ source: HomeWidgetSource, unit: String, now: Date = Date()) async -> HomeWidgetData? {
        var readings: [(date: TimeInterval, mgdl: Int, direction: String?)]?
        if !source.nightscoutURL.isEmpty {
            readings = await nightscout(source, now: now)
        }
        if readings == nil, !source.dexcomUsername.isEmpty, !source.dexcomPassword.isEmpty {
            readings = await dexcom(source)
        }
        guard let sorted = readings?.filter({ $0.mgdl > 0 }).sorted(by: { $0.date < $1.date }), sorted.count >= 2 else { return nil }
        let latest = sorted[sorted.count - 1]
        let prior = sorted[sorted.count - 2]
        let cutoff = latest.date - window
        let data = HomeWidgetData(
            readings: sorted.filter { $0.date >= cutoff }.map { HomeWidgetReading(date: $0.date, mgdl: Double($0.mgdl)) },
            trendCode: latest.direction,
            deltaMgdl: Double(latest.mgdl - prior.mgdl),
            unit: unit
        )
        // Never replace newer data the app wrote meanwhile.
        if let saved = HomeWidgetStore.load(), let savedLatest = saved.latest?.date, savedLatest >= latest.date { return saved }
        HomeWidgetStore.save(data)
        return data
    }

    private static func nightscout(_ source: HomeWidgetSource, now: Date) async -> [(date: TimeInterval, mgdl: Int, direction: String?)]? {
        var components = URLComponents(string: source.nightscoutURL)
        components?.path = "/api/v1/entries/sgv.json"
        var items = [
            URLQueryItem(name: "find[date][$gte]", value: String(Int((now.timeIntervalSince1970 - window) * 1000))),
            URLQueryItem(name: "count", value: "100"),
        ]
        if !source.nightscoutToken.isEmpty { items.append(URLQueryItem(name: "token", value: source.nightscoutToken)) }
        components?.queryItems = items
        guard let url = components?.url else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let rows = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return nil }
        return rows.compactMap { row in
            guard let sgv = (row["sgv"] as? NSNumber)?.intValue, let ms = (row["date"] as? NSNumber)?.doubleValue else { return nil }
            return (ms / 1000, sgv, row["direction"] as? String)
        }
    }

    // Same calls as the ShareClient pod the app uses (loopandlearn/dexcom-share-client-swift).
    private static let dexcomApplicationID = "d89443d2-327c-4a6f-89e5-496bbb0317db"

    private static func dexcomPOST(_ server: String, _ path: String, query: [URLQueryItem] = [], body: [String: String]? = nil) async -> Any? {
        guard var components = URLComponents(string: server + path) else { return nil }
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 12
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        request.addValue("application/json", forHTTPHeaderField: "Accept")
        request.addValue("Dexcom Share/3.0.2.11 CFNetwork/711.2.23 Darwin/14.0.0", forHTTPHeaderField: "User-Agent")
        if let body { request.httpBody = try? JSONSerialization.data(withJSONObject: body) }
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return try? JSONSerialization.jsonObject(with: data, options: .allowFragments)
    }

    private static func dexcom(_ source: HomeWidgetSource) async -> [(date: TimeInterval, mgdl: Int, direction: String?)]? {
        let server = source.dexcomServer == "US" ? "https://share2.dexcom.com" : "https://shareous1.dexcom.com"
        guard let accountID = await dexcomPOST(server, "/ShareWebServices/Services/General/AuthenticatePublisherAccount",
                                               body: ["accountName": source.dexcomUsername, "password": source.dexcomPassword,
                                                      "applicationId": dexcomApplicationID]) as? String,
              let session = await dexcomPOST(server, "/ShareWebServices/Services/General/LoginPublisherAccountById",
                                             body: ["accountId": accountID, "password": source.dexcomPassword,
                                                    "applicationId": dexcomApplicationID]) as? String,
              let rows = await dexcomPOST(server, "/ShareWebServices/Services/Publisher/ReadPublisherLatestGlucoseValues",
                                          query: [URLQueryItem(name: "sessionId", value: session),
                                                  URLQueryItem(name: "minutes", value: "360"),
                                                  URLQueryItem(name: "maxCount", value: "72")]) as? [[String: Any]]
        else { return nil }
        let trends = ["", "DoubleUp", "SingleUp", "FortyFiveUp", "Flat", "FortyFiveDown", "SingleDown", "DoubleDown", "NOT COMPUTABLE", "RATE OUT OF RANGE"]
        return rows.compactMap { row in
            // WT looks like "Date(1765400000000)" or "Date(1765400000000-0800)": the first run of digits is ms.
            guard let value = (row["Value"] as? NSNumber)?.intValue, let wt = row["WT"] as? String,
                  let open = wt.firstIndex(of: "("),
                  let ms = Double(String(wt[wt.index(after: open)...].prefix(while: \.isNumber))) else { return nil }
            var direction: String?
            if let code = row["Trend"] as? String { direction = code == "NotComputable" ? "NOT COMPUTABLE" : code == "RateOutOfRange" ? "RATE OUT OF RANGE" : code }
            else if let n = (row["Trend"] as? NSNumber)?.intValue, n >= 0, n < trends.count { direction = trends[n] }
            return (ms / 1000, value, direction)
        }
    }
}
