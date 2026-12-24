import Foundation

enum BeetleAction: String, CaseIterable {
    case claim = "catch", hunt, ubc = "claim-cheese", junk = "claim-junk"

    init?(command: String) {
        switch command {
        case "/claim": self = .claim
        case "/hunt": self = .hunt
        case "/ubc", "/cheese": self = .ubc
        case "/junk", "/faucet": self = .junk
        default: return nil
        }
    }

    var command: String { "/" + String(describing: self) }

    var label: String {
        switch self {
        case .claim: "Catch beetle"
        case .hunt: "Beetle Hunt"
        case .ubc: "UBC cheese"
        case .junk: "Junk Faucet"
        }
    }

    var timerKey: String {
        switch self {
        case .claim: "catchBeetle"
        case .hunt: "beetleHunt"
        case .ubc: "claimUBC"
        case .junk: "junkFaucet"
        }
    }
}

struct BeetleStatus: Decodable {
    let level: Int?
    let xp: Int?
    let beetle_count: Int?
    let inventory: [String: Int]?
    let cooldowns: [String: Double]

    func gains(from before: BeetleStatus) -> String? {
        guard let inventory, let previous = before.inventory else { return nil }
        return inventory.keys.sorted().compactMap { key -> String? in
            let count = inventory[key, default: 0]
            let old = previous[key, default: 0]
            guard old >= 0, count > old else { return nil }
            let name = key.replacingOccurrences(of: "_", with: " ")
            return "+\(count - old) \(name)"
        }.joined(separator: " · ")
    }

    static func shelf(_ name: String) -> URL? {
        let handle = name.lowercased().replacing(/^[@~]/, with: "")
        guard handle.wholeMatch(of: /[a-z0-9_.-]+/) != nil else { return nil }
        return URL(string: "https://www.remilia.net/api/beetle/trophy/~\(handle)/shelf")
    }

    static func remaining(until deadline: Date?, now: Date) -> String {
        guard let deadline, deadline > now else { return "ready" }
        guard let seconds = Int32(exactly: ceil(deadline.timeIntervalSince(now))) else { return "pending" }
        let hours = seconds / 3600, minutes = seconds / 60 % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, seconds % 60)
                         : String(format: "%d:%02d", minutes, seconds % 60)
    }
}

struct BeetleResult: Decodable {
    struct Reward: Decodable {
        let cheese: Int?
        let streak: Int?

        private enum Keys: String, CodingKey { case cheese, streak }

        init(from decoder: Decoder) throws {
            // Hunts can return a non-object result. Only cheese rewards have these fields.
            let fields = try? decoder.container(keyedBy: Keys.self)
            cheese = try fields?.decodeIfPresent(Int.self, forKey: .cheese)
            streak = try fields?.decodeIfPresent(Int.self, forKey: .streak)
        }
    }
    let success: Bool?
    let result: Reward?
    let cheese: Int?
    let streak: Int?
    let message: String?
    let cooldownMs: Double?
    let code: String?
    let error: Failure?

    struct Failure: Decodable {
        let code: String?
        let message: String?
        let cooldownMs: Double?
    }

    func checked(status: Int = 200) throws -> BeetleResult {
        if status == 403 || (error?.code ?? code) == "insufficient_scope" {
            throw BeetleIssue.access
        }
        if !(200..<300).contains(status) || success == false || error != nil {
            if let ms = error?.cooldownMs ?? cooldownMs, ms > 0 {
                throw BeetleIssue(message: "On cooldown.", cooldownMs: ms)
            }
            throw BeetleIssue(message: error?.message ?? message ?? "BeetleGame request failed.")
        }
        guard success == true || !reward.isEmpty else { throw ChatError.malformed }
        return self
    }

    var reward: String {
        var parts = [String]()
        if let amount = result?.cheese ?? cheese { parts.append("+\(amount) cheese") }
        if let days = result?.streak ?? streak { parts.append("streak \(days)") }
        return parts.joined(separator: " · ")
    }
}

struct BeetleIssue: LocalizedError {
    static let access = BeetleIssue(message: "BeetleGame access denied. Check permissions and sign in again.")
    let message: String
    var cooldownMs: Double? = nil
    var errorDescription: String? { message }
}

struct BeetlePanel {
    private(set) var updatedAt: Date?
    func ticker(now: Date) -> String {
        guard status != nil else { return "/cd" }
        let waiting = deadlines.filter { $0.value > now }
        guard let next = waiting.min(by: { $0.value < $1.value }) else { return "/cd · all ready" }
        let ready = BeetleAction.allCases.count - waiting.count
        return "\(next.key.command) \(BeetleStatus.remaining(until: next.value, now: now)) · \(ready) ready"
    }
    var status: BeetleStatus?
    var deadlines: [BeetleAction: Date] = [:]
    var busy = false
    var note: String?
    var problem: String?
    var shelf: URL?

    mutating func update(_ value: BeetleStatus) {
        updatedAt = .now
        status = value
        deadlines.removeAll()
        for action in BeetleAction.allCases {
            if let ms = value.cooldowns[action.timerKey], ms > 0 {
                deadlines[action] = Date.now.addingTimeInterval(ms / 1000)
            }
        }
    }
}
