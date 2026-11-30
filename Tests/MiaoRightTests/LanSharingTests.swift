import Foundation
import MiaoRightShared
import XCTest
@testable import MiaoRightKit

@MainActor
final class LanSharingTests: XCTestCase {
    private func directory() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("MiaoRight-LAN-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        return root
    }

    func testPasswordsAreSaltedAndNeverStoredAsPlainText() throws {
        let first = try LanShareUser.create(name: "alice", password: "test-password-123")
        let second = try LanShareUser.create(name: "alice", password: "test-password-123")
        XCTAssertNotEqual(first.salt, second.salt)
        XCTAssertNotEqual(first.passwordHash, second.passwordHash)
        XCTAssertEqual(Data(base64Encoded: first.passwordHash)?.count, 32)
        XCTAssertFalse(String(data: try JSONEncoder().encode(first), encoding: .utf8)!.contains("test-password-123"))
        XCTAssertThrowsError(try LanShareUser.create(name: "", password: "test-password-123"))
        XCTAssertThrowsError(try LanShareUser.create(name: "alice", password: "short"))
        XCTAssertThrowsError(try LanShareUser.create(name: "alice", password: "三个字"))
        XCTAssertNoThrow(try LanShareUser.create(name: "中文用户", password: "八个中文密码字符"))
    }

    func testAddingSharesPreservesFilesAndGrantsAnonymousReadOnly() throws {
        XCTAssertTrue(AppGroup.isIsolated)
        let root = try directory(), file = root.appendingPathComponent("原件.txt")
        try Data("keep original".utf8).write(to: file)
        let store = LanSharingStore(configurationURL: root.appendingPathComponent("settings/config.json"))
        try store.add([file, file], groupID: nil)
        XCTAssertEqual(store.configuration.shares.count, 1)
        let grants = store.configuration.shares[0].grants
        XCTAssertEqual(grants.map(\.principalID), [LanShareGrant.anonymousUserID])
        XCTAssertTrue(grants[0].read)
        XCTAssertFalse(grants[0].upload)
        XCTAssertFalse(store.isRunning)
        XCTAssertEqual(try Data(contentsOf: file), Data("keep original".utf8))
        XCTAssertThrowsError(try store.add([AppGroup.containerURLWithFallback], groupID: nil))
        let restored = LanSharingStore(configurationURL: root.appendingPathComponent("settings/config.json"))
        XCTAssertEqual(restored.configuration.shares, store.configuration.shares)
        let permissions = try FileManager.default.attributesOfItem(atPath: root.appendingPathComponent("settings/config.json").path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(permissions?.intValue, 0o600)
    }

    func testGrantDowngradeClearsDestructiveOperations() throws {
        let root = try directory(), store = LanSharingStore(configurationURL: root.appendingPathComponent("settings.json"))
        try store.saveGroup(name: "Team", userIDs: [])
        let group = try XCTUnwrap(store.configuration.groups.first)
        try store.add([root], groupID: group.id)
        let share = try XCTUnwrap(store.configuration.shares.first)
        XCTAssertTrue(share.grant(for: group.id).read)
        XCTAssertTrue(share.grant(for: LanShareGrant.anonymousUserID).read)
        try store.saveGrant(LanShareGrant(principalID: group.id, read: true, upload: true, overwrite: true, delete: true), shareID: share.id)
        try store.saveGrant(LanShareGrant(principalID: group.id, read: false, upload: true, overwrite: true, delete: true), shareID: share.id)
        let grant = try XCTUnwrap(store.configuration.shares.first).grant(for: group.id)
        XCTAssertFalse(grant.read); XCTAssertFalse(grant.upload); XCTAssertFalse(grant.overwrite); XCTAssertFalse(grant.delete)
        XCTAssertFalse(store.configuration.shares[0].grants.contains { $0.principalID == group.id })
    }

    func testAnonymousIsPerItemWhileAccountsRemainAvailable() throws {
        let root = try directory(), store = LanSharingStore(configurationURL: root.appendingPathComponent("settings.json"))
        try store.add([root], groupID: nil)
        let anonymous = store.configuration.shares[0].grant(for: LanShareGrant.anonymousUserID)
        XCTAssertTrue(anonymous.read)
        XCTAssertFalse(anonymous.upload)
        let shareID = store.configuration.shares[0].id
        try store.saveGrant(LanShareGrant(principalID: LanShareGrant.anonymousUserID), shareID: shareID)
        XCTAssertFalse(store.configuration.shares[0].grants.contains { $0.principalID == LanShareGrant.anonymousUserID })
        XCTAssertEqual(store.configuration.version, 2)
    }

    func testLegacyUserGrantsMigrateIntoPerUserGroups() throws {
        let userID = UUID(), shareID = UUID()
        let legacy = """
        {"version":1,"bindIP":"192.168.1.2","port":8787,"allowAnonymous":true,"users":[{"id":"\(userID)","name":"alice","salt":"AA==","passwordHash":"AA==","enabled":true}],"shares":[{"id":"\(shareID)","name":"Docs","path":"/tmp","enabled":true,"grants":[{"userID":"\(userID)","read":true,"upload":true,"overwrite":false,"delete":false}]}]}
        """
        let config = try JSONDecoder().decode(LanSharingConfiguration.self, from: Data(legacy.utf8))
        XCTAssertEqual(config.version, 2)
        let group = try XCTUnwrap(config.groups.first)
        XCTAssertEqual(group.name, "alice")
        XCTAssertEqual(group.userIDs, [userID])
        XCTAssertEqual(config.shares[0].grants.map(\.principalID), [group.id])
        XCTAssertEqual(config.shares[0].grants[0].upload, true)
    }

    func testRuntimeConfigurationExpandsGroupsAndMergesMemberRights() async throws {
        let root = try directory(), store = LanSharingStore(configurationURL: root.appendingPathComponent("settings.json"))
        try await store.saveUser(name: "reader", password: "original-password")
        let user = try XCTUnwrap(store.configuration.users.first)
        try store.saveGroup(name: "Readers", userIDs: [user.id])
        try store.saveGroup(name: "Uploaders", userIDs: [user.id])
        let first = try XCTUnwrap(store.configuration.groups.first { $0.name == "Readers" }).id
        let second = try XCTUnwrap(store.configuration.groups.first { $0.name == "Uploaders" }).id
        try store.add([root], groupID: first)
        let share = store.configuration.shares[0]
        try store.saveGrant(LanShareGrant(principalID: first, read: true, upload: false), shareID: share.id)
        try store.saveGrant(LanShareGrant(principalID: second, read: true, upload: true), shareID: share.id)
        let runtime = store.runtimeConfiguration.shares[0]
        let grant = try XCTUnwrap(runtime.grants.first { $0.principalID == user.id })
        XCTAssertTrue(grant.read)
        XCTAssertTrue(grant.upload)
        XCTAssertEqual(runtime.grants.filter { $0.principalID == user.id }.count, 1)
        try store.update { $0.users[0].enabled = false }
        XCTAssertFalse(store.runtimeConfiguration.shares[0].grants.contains { $0.principalID == user.id })
    }

    func testDeletingGroupRevokesItsGrantsAndRemovingUserLeavesGroups() async throws {
        let root = try directory(), store = LanSharingStore(configurationURL: root.appendingPathComponent("settings.json"))
        try await store.saveUser(name: "member", password: "{{SECRET_abcd1234}}")
        let user = try XCTUnwrap(store.configuration.users.first)
        try store.saveGroup(name: "Editors", userIDs: [user.id])
        let groupID = try XCTUnwrap(store.configuration.groups.first).id
        try store.add([root], groupID: groupID)
        try store.removeGroup(groupID)
        XCTAssertTrue(store.configuration.groups.isEmpty)
        XCTAssertFalse(store.configuration.shares[0].grants.contains { $0.principalID == groupID })
        XCTAssertEqual(store.configuration.shares[0].grants.map(\.principalID), [LanShareGrant.anonymousUserID])
    }

    func testResetPreservesDisabledUserAndItsGroups() async throws {
        let root = try directory()
        let store = LanSharingStore(configurationURL: root.appendingPathComponent("settings.json"))
        try await store.saveUser(name: "reader", password: "original-password")
        let original = try XCTUnwrap(store.configuration.users.first)
        try store.saveGroup(name: "Team", userIDs: [original.id])
        try store.update { $0.users[0].enabled = false }
        try await store.saveUser(name: original.name, password: "replacement-password", replacing: original.id)
        let updated = try XCTUnwrap(store.configuration.users.first)
        XCTAssertEqual(updated.id, original.id)
        XCTAssertFalse(updated.enabled)
        XCTAssertNotEqual(updated.passwordHash, original.passwordHash)
        XCTAssertEqual(store.groups(for: original.id).count, 1)
    }

    func testCorruptSettingsArePreservedInsteadOfOverwritten() throws {
        let file = try directory().appendingPathComponent("config.json")
        let original = Data("invalid configuration".utf8)
        try original.write(to: file)
        let store = LanSharingStore(configurationURL: file)
        XCTAssertNotNil(store.error)
        XCTAssertThrowsError(try store.update { $0.port = 9999 })
        XCTAssertEqual(try Data(contentsOf: file), original)
    }

    func testFinderActionAppearsAtTopLevelWithoutExecutionConfirmation() throws {
        let library = try XCTUnwrap(ScriptLibrary.libraryScript(named: "加入局域网共享…"))
        let action = library.toScript()
        XCTAssertEqual(NativeAction(script: action), .addToLanSharing)
        XCTAssertFalse(ScriptExecutor.shouldConfirm(action))
        let plan = QuickMenuPlan.sections(for: [.init(id: action.id, name: action.name, icon: action.icon, content: action.content)])
        XCTAssertEqual(plan.flatMap(\.actions).count, 1)
        XCTAssertNil(plan.first?.title)
    }
}
