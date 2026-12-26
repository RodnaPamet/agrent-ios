import Foundation
import Observation
import UIKit

/// The open farm's own logo, for the gold «Дом» button (owner, 2026-12-20,
/// #802): `GET /api/t/{slug}/farm-logo` (agri-saas #3634). Every member reads
/// it; a 404 is the ordinary answer for a farm without one, and then the
/// button shows the Agrent mark.
///
/// Kept in `ResponseCache` (keyed by person and farm, cleared at sign-out)
/// with its ETag, so the button has the logo at launch without waiting, and a
/// revalidation that answers 304 costs no bytes.
@Observable
@MainActor
final class FarmLogoStore {
    static let shared = FarmLogoStore()

    /// The open farm's logo, or nil for the Agrent mark.
    private(set) var image: UIImage?
    /// Whose `image` is, so a farm switch never shows the last farm's logo.
    private(set) var slug: String?

    private var loading: String?

    private init() {}

    /// Plain string building, read by the route contract off the main actor.
    nonisolated static func path(for slug: String) -> String { FarmPath.root(for: slug) + "/farm-logo" }

    private static func cacheKey(_ path: String) -> String? {
        CacheScope.current(for: path).map { ResponseCache.key(scope: $0, pathAndQuery: path) }
    }

    /// The open farm's logo: the cached copy at once, then the server's answer.
    func load() async {
        guard let slug = FarmPath.openSlug, loading != slug else { return }
        let path = Self.path(for: slug)
        let key = Self.cacheKey(path)
        var etag: String?
        if let key, let saved = await ResponseCache.shared.read(key) {
            etag = saved.etag
            if self.slug != slug { image = AccountAvatarAPI.image(from: saved.data) }
        } else if self.slug != slug {
            image = nil
        }
        self.slug = slug
        loading = slug
        defer { if loading == slug { loading = nil } }
        let epoch = SessionEpoch.current
        do {
            let (data, newTag) = try await APIClient.shared.conditionalData(
                for: path, ifNoneMatch: image == nil ? nil : etag)
            guard SessionEpoch.isCurrent(epoch), self.slug == slug,
                  let decoded = AccountAvatarAPI.image(from: data) else { return }
            image = decoded
            if let key { await ResponseCache.shared.write(key, data, etag: newTag) }
        } catch APIClient.APIError.notModified {
            if let key { await ResponseCache.shared.confirm(key) }
        } catch APIClient.APIError.http(404, _, _, _, _) {
            guard SessionEpoch.isCurrent(epoch), self.slug == slug else { return }
            await forget(slug)
        } catch {
            // Offline or a server error: keep what is shown.
        }
    }

    /// A logo just uploaded from this phone, shown without a round trip.
    func adopt(_ jpeg: Data, for slug: String) async {
        guard let decoded = AccountAvatarAPI.image(from: jpeg) else { return }
        self.slug = slug
        image = decoded
        if let key = Self.cacheKey(Self.path(for: slug)) { await ResponseCache.shared.remove(key) }
    }

    /// The farm's logo removed: back to the Agrent mark.
    func forget(_ slug: String) async {
        if let key = Self.cacheKey(Self.path(for: slug)) { await ResponseCache.shared.remove(key) }
        if self.slug == slug { image = nil }
    }

    /// Sign-out: nothing of the farm stays on screen (`ResponseCache` is
    /// emptied with the rest).
    func reset() {
        image = nil
        slug = nil
        loading = nil
    }
}

/// Upload and removal, owner and admins only (owner, 2026-12-20).
enum FarmLogoAPI {
    /// Sharp at the ring's size on a 3× screen; the server keeps 512² too.
    static let side = 512

    static func upload(_ jpeg: Data, for slug: String) async throws {
        _ = try await APIClient.shared.postMultipart(
            FarmLogoStore.path(for: slug), file: jpeg, fileName: "logo.jpg", mimeType: "image/jpeg")
    }

    static func remove(for slug: String) async throws {
        _ = try await APIClient.shared.deleteReturningData(FarmLogoStore.path(for: slug))
    }
}

enum FarmLogoWords {
    static let title = "Лого на стопанството"
    static let upload = "Качи лого"
    static let change = "Смени логото"
    static let remove = "Премахни логото"
    static let working = "Обработка…"
    static let note = "Показва се в златния бутон «Дом» на всички в стопанството."
    static let withoutLogo = "Докато няма лого, там е знакът на Agrent."
    static let changed = "Логото е сменено."
    static let removed = "Логото е премахнато."
    static let confirmRemove = "Да премахнем ли логото?"
    static let confirmRemoveNote = "Бутонът «Дом» на телефоните в стопанството отново ще показва знака на Agrent."
}
