import Foundation
import Security

/// A per-device ID kept in the Keychain, so it survives app reinstalls (unlike identifierForVendor).
/// Falls back to UserDefaults if the Keychain is unavailable (e.g. unsigned simulator builds).
enum DeviceIdentity {
    static let id: String = load() ?? create()

    private static let service = "com.younhj.nearbychess.device"
    private static let account = "deviceID"
    private static let defaultsKey = "deviceID"

    private static func load() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
           let data = result as? Data, let value = String(data: data, encoding: .utf8) {
            return value
        }
        return UserDefaults.standard.string(forKey: defaultsKey)
    }

    private static func create() -> String {
        let value = UUID().uuidString
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        SecItemAdd(item as CFDictionary, nil)
        UserDefaults.standard.set(value, forKey: defaultsKey)
        return value
    }
}

/// Last known nickname for every nearby opponent, keyed by their device ID.
final class KnownPlayers: ObservableObject {
    struct Player: Codable {
        var name: String
        var previousNames: [String]
        var lastSeen: Date
    }

    @Published private(set) var players: [String: Player] = [:]
    private static let key = "knownPlayers"

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let stored = try? JSONDecoder().decode([String: Player].self, from: data) {
            players = stored
        }
    }

    func saw(_ deviceID: String, name: String) {
        var player = players[deviceID] ?? Player(name: name, previousNames: [], lastSeen: Date())
        if player.name != name {
            player.previousNames.removeAll { $0 == name }
            player.previousNames.append(player.name)
            player.name = name
        }
        player.lastSeen = Date()
        players[deviceID] = player
        if let data = try? JSONEncoder().encode(players) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    func name(for deviceID: String?) -> String? {
        deviceID.flatMap { players[$0]?.name }
    }
}
