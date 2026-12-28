import CryptoKit
import Foundation
import Security

/// What of a person's own messages may be on this phone's disk (#145).
///
/// ── The one exception, and exactly this wide (owner, 2026-12-28) ──
///
/// Messaging never touches the disk. The exception: a person's OWN unsent
/// direct message, until it is sent, they discard it or they sign out, and
/// the names of their conversations, so one can be opened with no signal.
/// With a name goes the conversation's id, and whether it is the person's own
/// request still without an answer.
///
/// NOTHING THE OTHER PERSON WROTE. So a kept answer names the message it
/// answers by id and not by its words, and the inbox's `title`, which is the
/// newest message's text, is not here. A field added to this type is a
/// change to that decision.
struct KeptMessages: Codable, Equatable, Sendable {
    struct Conversation: Codable, Equatable, Sendable, Identifiable {
        let id: String
        let name: String
    }

    struct Message: Codable, Equatable, Sendable {
        let conversationID: String
        /// Who it is to, for the list: the conversation may no longer be in
        /// the server's own.
        let name: String?
        let text: String
        let replyToID: String?
        let farmSlug: String?
        let key: String
        let writtenAt: Date
        /// An attempt was on its way when this was written.
        var sending: Bool
        /// Handed back to the person, and what was said.
        var failure: String?
        var unknown: Int
        var mayHaveArrived: Bool
    }

    var conversations: [Conversation] = []
    /// My own requests nobody had answered when last seen: the conversation's
    /// id, and when my one message in it was sent.
    var requests: [String: Date] = [:]
    var messages: [Message] = []
    /// Messages this version could not read, exactly as they were found.
    var unread: [JSONValue] = []

    var isEmpty: Bool { conversations.isEmpty && requests.isEmpty && messages.isEmpty && unread.isEmpty }
}

/// ── A file written by another version ──
///
/// This is the only copy of what the person wrote, so what is not understood
/// is never written over. One message is set aside and carried along
/// (`unread`); a whole file of a later format is left alone
/// (`MessageVault.Reading.unreadable`). The names are the server's and come
/// again: not understood, they are simply missing.
extension KeptMessages {
    /// Raised only for a change that an earlier version must not touch.
    static let format = 1

    struct LaterFormat: Error {}

    private enum CodingKeys: String, CodingKey { case format, conversations, requests, messages }

    init(from decoder: Decoder) throws {
        let kept = try decoder.container(keyedBy: CodingKeys.self)
        guard try kept.decodeIfPresent(Int.self, forKey: .format) ?? 1 <= Self.format else { throw LaterFormat() }
        conversations = (try? kept.decodeIfPresent([Conversation].self, forKey: .conversations)) ?? []
        requests = (try? kept.decodeIfPresent([String: Date].self, forKey: .requests)) ?? [:]
        guard kept.contains(.messages) else { return }
        var list = try kept.nestedUnkeyedContainer(forKey: .messages)
        while !list.isAtEnd {
            // One that fails is not passed over: it is read again as it is.
            if let message = try? list.decode(Message.self) {
                messages.append(message)
            } else {
                unread.append(try list.decode(JSONValue.self))
            }
        }
    }

    func encode(to encoder: Encoder) throws {
        var kept = encoder.container(keyedBy: CodingKeys.self)
        try kept.encode(Self.format, forKey: .format)
        try kept.encode(conversations, forKey: .conversations)
        try kept.encode(requests, forKey: .requests)
        var list = kept.nestedUnkeyedContainer(forKey: .messages)
        for message in messages { try list.encode(message) }
        for message in unread { try list.encode(message) }
    }
}

/// `KeptMessages` as one encrypted file per person.
///
/// ── Three locks ──
///
///  1. AES-GCM under a random key in the Keychain, for this device only. A
///     copy of the file is worth nothing without it, and `erase` deletes the
///     key as well, so a file that could not be deleted cannot be read.
///  2. The person's id is authenticated with the text. A's file renamed to
///     B's still does not open for B.
///  3. File protection, and out of every backup.
///
/// `UntilFirstUserAuthentication`, as the outbox and the tokens have, and
/// not `complete`: a message is sent from a phone that has just been locked
/// and put in a pocket, and its outcome has to be written down then too.
/// Otherwise the next launch would find a sent message still waiting.
///
/// ── «Cannot be read now» is not «there is nothing» ──
///
/// iOS may start the app before the phone's first unlock. Taking that for an
/// empty file would write an empty one over the person's words, so it is an
/// answer of its own (`locked`).
struct MessageVault: Sendable {
    enum Reading: Equatable, Sendable {
        case nothing
        case kept(KeptMessages)
        case locked
        /// Opened, and not understood (`KeptMessages.format`): not to be
        /// written over, though nothing new can be kept beside it.
        case unreadable
    }

    /// The key's own store: the Keychain, or a test's variable.
    struct KeyStore: Sendable {
        enum Found: Sendable {
            case key(Data)
            case missing
            case locked
        }

        let load: @Sendable () -> Found
        /// False when it was not stored; then nothing may be written under it.
        let save: @Sendable (Data) -> Bool
        let delete: @Sendable () -> Void
    }

    let directory: URL
    let keys: KeyStore

    /// Application Support and not Caches: iOS empties Caches when it needs
    /// room, and this is the only copy of what the person wrote.
    init(directoryName: String = "WaitingMessages", keys: KeyStore = .keychain) {
        directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(directoryName, isDirectory: true)
        self.keys = keys
    }

    func read(for owner: String) -> Reading {
        let file = url(for: owner)
        guard FileManager.default.fileExists(atPath: file.path) else { return .nothing }
        guard let sealed = try? Data(contentsOf: file) else { return .locked }
        switch keys.load() {
        case .locked:
            return .locked
        case .missing:
            // Never readable again.
            try? FileManager.default.removeItem(at: file)
            return .nothing
        case .key(let key):
            guard let box = try? AES.GCM.SealedBox(combined: sealed),
                  let plain = try? AES.GCM.open(box, using: SymmetricKey(data: key), authenticating: Data(owner.utf8))
            else { return .nothing }
            guard let kept = try? JSONDecoder().decode(KeptMessages.self, from: plain) else { return .unreadable }
            return .kept(kept)
        }
    }

    /// Whether it is on the disk now. Nothing to keep is no file at all.
    func write(_ kept: KeptMessages, for owner: String) -> Bool {
        let file = url(for: owner)
        if kept.isEmpty {
            try? FileManager.default.removeItem(at: file)
            return !FileManager.default.fileExists(atPath: file.path)
        }
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            // The folder and not the file: an atomic write replaces the file,
            // and what was set on the old one goes with it.
            var folder = directory
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
            guard let key = sealingKey(),
                  let sealed = try AES.GCM.seal(JSONEncoder().encode(kept), using: key,
                                                authenticating: Data(owner.utf8)).combined
            else { return false }
            try sealed.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch {
            // Never the text, nor whose it is.
            Log.cache.error("could not keep the waiting messages")
            return false
        }
    }

    /// Everybody's, and the key. Sign-out calls this once the identity is
    /// already cleared, so there is no «whose» left to ask.
    func erase() {
        keys.delete()
        try? FileManager.default.removeItem(at: directory)
    }

    private func sealingKey() -> SymmetricKey? {
        switch keys.load() {
        case .key(let data): return SymmetricKey(data: data)
        case .locked: return nil
        case .missing:
            let made = SymmetricKey(size: .bits256)
            return keys.save(made.withUnsafeBytes { Data($0) }) ? made : nil
        }
    }

    /// The id hashed, so the file's name does not say whose it is.
    func url(for owner: String) -> URL {
        let name = SHA256.hash(data: Data(owner.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(name)
    }
}

extension MessageVault.KeyStore {
    /// `ThisDeviceOnly`, so the key goes into no backup and to no other
    /// phone. `AfterFirstUnlock` for the reason the file has.
    static let keychain = MessageVault.KeyStore(
        load: {
            var query = messageKeyItem()
            query[kSecReturnData as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitOne
            var found: CFTypeRef?
            switch SecItemCopyMatching(query as CFDictionary, &found) {
            case errSecSuccess:
                guard let key = found as? Data else { return .missing }
                return .key(key)
            case errSecItemNotFound: return .missing
            default: return .locked
            }
        },
        save: { key in
            var add = messageKeyItem()
            add[kSecValueData as String] = key
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        },
        delete: { SecItemDelete(messageKeyItem() as CFDictionary) }
    )
}

private func messageKeyItem() -> [String: Any] {
    [kSecClass as String: kSecClassGenericPassword,
     kSecAttrService as String: "bg.agrent.app.messages",
     kSecAttrAccount as String: "waiting"]
}
