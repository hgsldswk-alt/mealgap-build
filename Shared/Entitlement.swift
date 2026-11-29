import Foundation
import Security

struct Entitlement: Codable, Equatable, Sendable {
    static let legacyTrialDays = 30
    var firstOpen: Date
    var proStartedAt: Date?
    var trialClaimedAt: Date?
    var purchasedPro = false
    var trialDays: Int
    var welcomePending: Bool?

    init(firstOpen: Date = Date(), trialDays: Int = 0, purchasedPro: Bool = false) {
        self.firstOpen = firstOpen
        self.trialDays = trialDays
        self.purchasedPro = purchasedPro
        welcomePending = trialDays == 0
    }

    private enum CodingKeys: String, CodingKey {
        case firstOpen, proStartedAt, trialClaimedAt, purchasedPro, trialDays, welcomePending
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        firstOpen = try values.decode(Date.self, forKey: .firstOpen)
        proStartedAt = try values.decodeIfPresent(Date.self, forKey: .proStartedAt)
        trialClaimedAt = try values.decodeIfPresent(Date.self, forKey: .trialClaimedAt)
        purchasedPro = try values.decodeIfPresent(Bool.self, forKey: .purchasedPro) ?? false
        trialDays = try values.decodeIfPresent(Int.self, forKey: .trialDays) ?? Self.legacyTrialDays
        welcomePending = try values.decodeIfPresent(Bool.self, forKey: .welcomePending)
    }

    var trialStart: Date {
        let local = proStartedAt ?? firstOpen
        return min(local, trialClaimedAt ?? local)
    }
    var trialEnd: Date { trialStart.addingTimeInterval(Double(trialDays) * 86400) }
    func remainingDays(at now: Date) -> Int {
        guard trialDays > 0, now < trialEnd else { return 0 }
        return Int(ceil(min(Double(trialDays), trialEnd.timeIntervalSince(now) / 86400)))
    }
    func hasPro(at now: Date, free: Bool = Launch.isFree) -> Bool {
        free || purchasedPro || (trialDays > 0 && now >= trialStart && now < trialEnd)
    }
    mutating func open(at now: Date, free: Bool) {
        if !free && proStartedAt == nil { proStartedAt = now }
    }
    mutating func applyVerified(pro: Bool? = nil, trial: Date? = nil) {
        if let pro { purchasedPro = pro }
        if let trial {
            trialClaimedAt = min(trialClaimedAt ?? trial, trial)
            trialDays = Self.legacyTrialDays
            welcomePending = false
        }
    }
}

actor EntitlementVault {
    static let shared = EntitlementVault()
    private var cached: Entitlement?
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.hgsldswk.mealgap.entitlement", kSecAttrAccount as String: "local"]
    }

    func open(at now: Date) throws -> Entitlement {
        if let cached { return cached }
        if Launch.testing {
            let expired = Launch.arguments.contains("-expired")
            let legacy = expired || Launch.arguments.contains("-legacy")
            var value = Entitlement(firstOpen: expired ? now.addingTimeInterval(-31 * 86400) : now,
                                    trialDays: legacy ? Entitlement.legacyTrialDays : 0,
                                    purchasedPro: Launch.arguments.contains("-purchased"))
            if UserDefaults.standard.bool(forKey: "ui.welcomeShown") { value.welcomePending = false }
            cached = value
            return value
        }
        var request = query
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        let loaded: Entitlement
        if status == errSecItemNotFound { loaded = Entitlement(firstOpen: now) }
        else if status == errSecSuccess, let data = result as? Data { loaded = try JSONDecoder().decode(Entitlement.self, from: data) }
        else { throw MealError.storage }
        var current = loaded
        current.open(at: now, free: Launch.isFree)
        if status == errSecItemNotFound || current != loaded { try save(current) }
        cached = current
        return current
    }

    func verify(pro: Bool? = nil, trial: Date? = nil) throws -> Entitlement {
        let previous = try open(at: Launch.now())
        var current = previous
        current.applyVerified(pro: pro, trial: trial)
        if current != previous { try save(current) }
        return current
    }

    func finishWelcome() throws -> Entitlement {
        var current = try open(at: Launch.now())
        current.welcomePending = false
        try save(current)
        if Launch.testing { UserDefaults.standard.set(true, forKey: "ui.welcomeShown") }
        return current
    }

    private func save(_ value: Entitlement) throws {
        if !Launch.testing {
            let data = try JSONEncoder().encode(value)
            let attrs = [kSecValueData as String: data]
            let status = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
            if status == errSecItemNotFound {
                var add = query
                add[kSecValueData as String] = data
                add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
                guard SecItemAdd(add as CFDictionary, nil) == errSecSuccess else { throw MealError.storage }
            } else if status != errSecSuccess { throw MealError.storage }
        }
        cached = value
    }
}
