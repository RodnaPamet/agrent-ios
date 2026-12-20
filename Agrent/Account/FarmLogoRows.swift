import PhotosUI
import SwiftUI

/// «Лого на стопанството» in «Админ» (owner, 2026-12-20, #802): the picture
/// in the gold «Дом» button, for everyone on the farm. Owner and admins only —
/// the server refuses anyone else (`ADMIN_FORBIDDEN_FOR_ROLE`), and the rows
/// are not offered to them.
///
/// The photo is squared and made a 512² JPEG on the phone, as the account
/// picture is (`AccountPicture.jpeg`), so no location or camera data leaves
/// it; the server squares and re-encodes again.
struct FarmLogoRows: View {
    let slug: String
    var logos: FarmLogoStore = .shared

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var picked: PhotosPickerItem?
    @State private var working = false
    @State private var failure: String?
    @State private var confirmingRemove = false

    var body: some View {
        let hasLogo = logos.slug == slug && logos.image != nil
        let title = hasLogo ? FarmLogoWords.change : FarmLogoWords.upload
        let iconless = typeSize.isAccessibilitySize

        HStack(spacing: 14) {
            // The button as the farm will see it.
            HomeRingFace(logos: logos, press: .shared)
                .frame(width: 52, height: 52)
            PhotosPicker(selection: $picked, matching: .images, preferredItemEncoding: .current) {
                if iconless { Text(title) } else { Label(title, systemImage: "photo") }
            }
            .disabled(working)
            .accessibilityInputLabels(A11y.spokenNames(title, hasLogo ? "Change logo" : "Upload logo"))
        }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil
            Task { await send(item) }
        }
        .onChange(of: failure) { _, now in
            guard let now else { return }
            AccessibilityNotification.Announcement(now).post()
        }

        if hasLogo {
            Button(role: .destructive) {
                confirmingRemove = true
            } label: {
                if iconless { Text(FarmLogoWords.remove) } else { Label(FarmLogoWords.remove, systemImage: "xmark.circle") }
            }
            .disabled(working)
            .accessibilityInputLabels(A11y.spokenNames(FarmLogoWords.remove, "Remove logo"))
            // Everyone on the farm loses it from their phone, so ask.
            .confirmationDialog(FarmLogoWords.confirmRemove, isPresented: $confirmingRemove, titleVisibility: .visible) {
                Button(FarmLogoWords.remove, role: .destructive) { Task { await remove() } }
            } message: {
                Text(FarmLogoWords.confirmRemoveNote)
            }
        }

        if working {
            HStack(spacing: 10) {
                ProgressView()
                Text(FarmLogoWords.working)
            }
            .foregroundStyle(Palette.secondaryText)
            .accessibilityElement(children: .combine)
        }

        if let failure {
            Text(failure)
                .foregroundStyle(Palette.error)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func send(_ item: PhotosPickerItem) async {
        guard !working else { return }
        working = true
        failure = nil
        defer { working = false }
        let epoch = SessionEpoch.current
        do {
            let original: Data
            do {
                guard let loaded = try await item.loadTransferable(type: Data.self) else {
                    throw AccountPicture.Failure.notLoaded
                }
                original = loaded
            } catch {
                throw AccountPicture.Failure.notLoaded
            }
            let jpeg = try await AccountPicture.jpeg(from: original, side: FarmLogoAPI.side)
            try await FarmLogoAPI.upload(jpeg, for: slug)
            guard SessionEpoch.isCurrent(epoch) else { return }
            await logos.adopt(jpeg, for: slug)
            AccessibilityNotification.Announcement(FarmLogoWords.changed).post()
        } catch {
            guard SessionEpoch.isCurrent(epoch) else { return }
            failure = AccountPicture.message(for: error)
        }
    }

    private func remove() async {
        guard !working else { return }
        working = true
        failure = nil
        defer { working = false }
        let epoch = SessionEpoch.current
        do {
            try await FarmLogoAPI.remove(for: slug)
            guard SessionEpoch.isCurrent(epoch) else { return }
            await logos.forget(slug)
            AccessibilityNotification.Announcement(FarmLogoWords.removed).post()
        } catch {
            guard SessionEpoch.isCurrent(epoch) else { return }
            failure = UserMessage.text(for: error)
        }
    }
}
