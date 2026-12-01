import CommonCrypto
import Foundation
import MiaoRightShared
import Security

struct LanShareGrant: Codable, Equatable, Sendable {
    static let anonymousUserID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
    /// A user group, or the anonymous sentinel. Kept under the legacy `userID`
    /// key because the bundled Dufs adapter consumes per-account grants.
    var principalID: UUID
    var read = false
    var upload = false
    var overwrite = false
    var delete = false

    enum CodingKeys: String, CodingKey {
        case principalID = "userID"
        case read, upload, overwrite, delete
    }

    init(principalID: UUID, read: Bool = false, upload: Bool = false, overwrite: Bool = false, delete: Bool = false) {
        self.principalID = principalID
        self.read = read
        self.upload = upload
        self.overwrite = overwrite
        self.delete = delete
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        principalID = try values.decode(UUID.self, forKey: .principalID)
        read = try values.decodeIfPresent(Bool.self, forKey: .read) ?? false
        upload = try values.decodeIfPresent(Bool.self, forKey: .upload) ?? false
        overwrite = try values.decodeIfPresent(Bool.self, forKey: .overwrite) ?? false
        delete = try values.decodeIfPresent(Bool.self, forKey: .delete) ?? false
    }
}

struct LanShareGroup: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var userIDs: [UUID] = []

    static func create(name: String, userIDs: [UUID], id: UUID = UUID()) throws -> Self {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 48,
              !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            throw LanSharingError.message(L10n.text("用户组名称不能为空，最多 48 个字符。", "Enter a group name of up to 48 characters."))
        }
        return Self(id: id, name: name, userIDs: Array(Set(userIDs)))
    }
}

struct LanShareUser: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var salt: String
    var passwordHash: String
    var enabled = true

    static func create(name: String, password: String, id: UUID = UUID()) throws -> Self {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 48, !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
              password.count >= 8, password.utf8.count <= 256 else {
            throw LanSharingError.message(L10n.text("用户名不能为空，密码至少 8 个字符，最多 256 字节。", "Enter a username and a password of at least 8 characters and up to 256 bytes."))
        }
        var salt = [UInt8](repeating: 0, count: 16)
        guard SecRandomCopyBytes(kSecRandomDefault, salt.count, &salt) == errSecSuccess else { throw LanSharingError.message(L10n.text("无法生成密码盐值，请重试。", "Unable to generate a password salt. Try again.")) }
        var hash = [UInt8](repeating: 0, count: 32)
        let passwordBytes = Array(password.utf8)
        let status = passwordBytes.withUnsafeBytes { bytes in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), bytes.baseAddress?.assumingMemoryBound(to: Int8.self), passwordBytes.count,
                                salt, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 600_000, &hash, hash.count)
        }
        guard status == kCCSuccess else { throw LanSharingError.message(L10n.text("密码处理失败，请重试。", "Unable to process the password. Try again.")) }
        return Self(id: id, name: name, salt: Data(salt).base64EncodedString(), passwordHash: Data(hash).base64EncodedString())
    }
}

struct LanSharedItem: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var path: String
    var enabled = true
    var grants: [LanShareGrant] = []
    var url: URL { URL(fileURLWithPath: path) }
    var isDirectory: Bool { (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
    var isAvailable: Bool { FileManager.default.fileExists(atPath: path) }
    func grant(for principalID: UUID) -> LanShareGrant { grants.first { $0.principalID == principalID } ?? LanShareGrant(principalID: principalID) }
}

struct LanSharingConfiguration: Codable, Equatable, Sendable {
    var version = 2
    var bindIP = ""
    var port: UInt16 = 8787
    var maxUploadBytes: UInt64 = 20 * 1024 * 1024 * 1024
    var users: [LanShareUser] = []
    var groups: [LanShareGroup] = []
    var shares: [LanSharedItem] = []
    var autoStart = false

    init() {}
    enum CodingKeys: String, CodingKey { case version, bindIP, port, maxUploadBytes, users, groups, shares, autoStart }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = 2
        bindIP = try values.decodeIfPresent(String.self, forKey: .bindIP) ?? ""
        port = try values.decodeIfPresent(UInt16.self, forKey: .port) ?? 8787
        maxUploadBytes = try values.decodeIfPresent(UInt64.self, forKey: .maxUploadBytes) ?? 20 * 1024 * 1024 * 1024
        users = try values.decodeIfPresent([LanShareUser].self, forKey: .users) ?? []
        shares = try values.decodeIfPresent([LanSharedItem].self, forKey: .shares) ?? []
        if let storedGroups = try values.decodeIfPresent([LanShareGroup].self, forKey: .groups) {
            groups = storedGroups
        } else {
            migrateLegacyUserGrants()
        }
        autoStart = try values.decodeIfPresent(Bool.self, forKey: .autoStart) ?? false
    }

    /// Earlier builds granted shares directly to accounts. Creating one
    /// group per account preserves the exact access they had.
    private mutating func migrateLegacyUserGrants() {
        guard !users.isEmpty else { return }
        var groupIDByUser: [UUID: UUID] = [:]
        for user in users {
            let group = LanShareGroup(name: user.name, userIDs: [user.id])
            groupIDByUser[user.id] = group.id
            groups.append(group)
        }
        for shareIndex in shares.indices {
            for grantIndex in shares[shareIndex].grants.indices {
                let principal = shares[shareIndex].grants[grantIndex].principalID
                if let groupID = groupIDByUser[principal] {
                    shares[shareIndex].grants[grantIndex].principalID = groupID
                }
            }
        }
    }
}

enum LanSharingError: LocalizedError {
    case message(String)
    var errorDescription: String? { switch self { case .message(let message): message } }
}
