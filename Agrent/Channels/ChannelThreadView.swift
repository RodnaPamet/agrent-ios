import PhotosUI
import SwiftUI

/// What opens a thread: the post, and the channel it is in as the person had
/// it. A post does not say which channel it belongs to, and the thread needs
/// that for «@», «Полезно» and what a closed channel or a ban takes away.
struct ChannelThreadLink: Hashable, Sendable {
    let post: ChannelPost
    let channel: Channel
}

/// One post and its replies, oldest first (#2986: a thread reads in the
/// order it was said). The asker marks a question «Решено»; members reply.
struct ChannelThreadView: View {
    let channel: Channel

    @State private var post: ChannelPost
    @State private var replies: [ChannelPost] = []
    @State private var hasMore = false
    @State private var loaded = false
    /// The post was removed by a moderator or hidden by reports (agri-saas
    /// #3719): no replies are served and none is taken.
    @State private var parentHidden = false
    @State private var failure: String?
    @State private var replying = false
    @State private var people = CurrentUserStore.shared
    @State private var flags = FeatureFlags.shared
    @State private var opener = DirectConversationOpener()
    @State private var reporting: ReportSubject?
    @State private var blockingAuthor: String?
    @State private var confirmingBlock = false
    @State private var removal = ChannelPostRemoval.shared
    @State private var deleting: ChannelPost?
    /// The conversation «Пиши» opens goes onto «Канали»'s stack as a value.
    @Environment(\.pushRoute) private var pushRoute

    init(_ link: ChannelThreadLink) {
        channel = link.channel
        _post = State(initialValue: link.post)
    }

    /// The post as it reads now, my own «Изтрий» included.
    private var shown: ChannelPost { removal.shown(post) }

    /// Only the asker resolves their own question (`CHANNEL_NOT_THE_ASKER`).
    private var mayResolve: Bool {
        post.isQuestion && !shown.deleted && people.user?.id == post.authorUserId
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    ChannelPostRow(post: shown, showsMedia: true, banned: channel.banned)
                        .contextMenu { safetyItems(shown) }
                        .accessibilityActions { safetyItems(shown) }
                    ChannelHelpfulControl(post: shown, mayWrite: channel.mayWrite)
                }
                if let target = writeTarget(shown) {
                    writeButton(target)
                }
            }
            .pageRow()
            if channel.closed || channel.banned {
                Section { ChannelStandingNote(channel: channel) }.pageRow()
            }
            if mayResolve {
                Section {
                    Button(post.resolvedAt == nil ? "Отбележи като решен" : "Отвори отново") {
                        Task { await toggleResolved() }
                    }
                    .buttonStyle(.borderless)
                    .accessibilityInputLabels(post.resolvedAt == nil
                        ? A11y.spokenNames("Отбележи като решен", "Решено", "Resolved")
                        : A11y.spokenNames("Отвори отново", "Reopen"))
                }
                .pageRow()
            }
            if let failure {
                Section { Text(failure).font(.footnote).foregroundStyle(Palette.error) }.pageRow()
            }
            Section {
                if parentHidden {
                    Text(ChannelWords.parentHidden).font(.subheadline).foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                } else if loaded, replies.isEmpty {
                    Text("Още няма отговори.").font(.subheadline).foregroundStyle(Palette.secondaryText)
                }
                ForEach(replies) { held in
                    let reply = removal.shown(held)
                    VStack(alignment: .leading, spacing: 6) {
                        ChannelPostRow(post: reply, showsMedia: true, banned: channel.banned)
                            .contextMenu {
                                if let target = writeTarget(reply) {
                                    Button { Task { await open(target) } } label: {
                                        Label(ChannelWords.write(target.farm), systemImage: "bubble.left")
                                    }
                                }
                                safetyItems(reply)
                            }
                            .accessibilityActions { safetyItems(reply) }
                        ChannelHelpfulControl(post: reply, mayWrite: channel.mayWrite)
                    }
                }
                if hasMore {
                    Button("Още отговори") { Task { await loadMore() } }
                        .buttonStyle(.borderless)
                        .accessibilityInputLabels(A11y.spokenNames("Още отговори", "More replies"))
                }
            } header: {
                SectionHeader("Отговори")
            }
            .pageRow()
        }
        .pageBackground()
        .inlineTitle(post.isQuestion ? "Въпрос" : "Публикация")
        .toolbar {
            // Not under a removed or hidden post either: the server refuses
            // that reply (agri-saas #3719).
            if !shown.deleted, !parentHidden, !channel.closed, !channel.banned {
                ScreenAction(title: "Отговори", systemImage: "arrowshape.turn.up.left",
                             spoken: A11y.spokenNames("Отговори", "Reply")) { replying = true }
            }
        }
        .refreshable { await PullToRefresh.bounded { await loadPost(); await loadFirst() } }
        .task { await loadFirst() }
        .onAppear {
            UsageEvents.shared.screen(.channelThread)
            ChannelHelpful.shared.clearRefusal()
        }
        // A frame names the channel, not the post, so any channel frame reads
        // this thread's replies again (#605).
        .onReceive(NotificationCenter.default.publisher(for: LiveUpdates.frameNotification)) { note in
            guard let frame = note.object as? LiveUpdates.Frame, frame.kind == .channel else { return }
            Task { await loadFirst() }
        }
        .sheet(item: $reporting, content: ReportSheet.init)
        .personBlockConfirmation(isPresented: $confirmingBlock, userID: blockingAuthor) {
            replies.removeAll { $0.authorUserId == blockingAuthor }
        }
        .channelPostRemoval(asking: $deleting) { await loadPost(); await loadFirst() }
        .sheet(isPresented: $replying) {
            ChannelComposer(mode: .reply(postID: post.id, channelID: channel.id)) { Task { await loadFirst() } }
        }
    }

    /// «Сигнализирай» and «Блокирай потребителя» on someone else's post,
    /// «Изтрий» on my own.
    @ViewBuilder
    private func safetyItems(_ post: ChannelPost) -> some View {
        if post.isReportable(by: people.user?.id) {
            SafetyMenuItems(
                report: { reporting = .channelPost(post.id) },
                block: flags.isOn(SafetyAPI.blockFlag)
                    ? { blockingAuthor = post.authorUserId; confirmingBlock = true } : nil)
        } else if post.isDeletable(by: people.user?.id) {
            DeletePostItem { deleting = post }
        }
    }

    /// «Пиши» on a post: personal messages on, a published farm page behind
    /// the post, and not my own. The words name the FARM — the message
    /// reaches its owner, who may not be the author (agri-saas #3043).
    private func writeTarget(_ post: ChannelPost) -> (handle: String, farm: String?)? {
        guard flags.isOn(DirectMessagesAPI.flag), !post.deleted,
              let handle = post.author?.farmHandle, !handle.isEmpty,
              post.authorUserId != people.user?.id else { return nil }
        return (handle, post.author?.farmName)
    }

    private func writeButton(_ target: (handle: String, farm: String?)) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { Task { await open(target) } } label: {
                HStack(spacing: 8) {
                    Label(ChannelWords.write(target.farm), systemImage: "bubble.left")
                    if opener.opening { Spacer(); ProgressView() }
                }
            }
            .buttonStyle(.borderless)
            .disabled(opener.opening)
            .accessibilityInputLabels(A11y.spokenNames("Пиши", "Съобщение", "Message"))
            if let failure = opener.failure {
                Text(failure).font(.footnote).foregroundStyle(Palette.error)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// NOT FIRED — opening creates a request the farm's owner sees.
    private func open(_ target: (handle: String, farm: String?)) async {
        if let id = await opener.open(handle: target.handle) {
            pushRoute(.directConversation(id: id, title: target.farm))
        }
    }

    /// The post itself as the server has it now: `loadFirst` reads only the
    /// replies, so a post deleted by a request whose answer was lost would go
    /// on being drawn. Unread, the one in hand stays.
    private func loadPost() async {
        if let now = try? await ChannelsAPI.post(post.id).post { post = now }
    }

    private func loadFirst() async {
        do {
            let page = try await ChannelsAPI.replies(post.id)
            // Merged, not replaced (#677): a live frame, a pull or a sent
            // reply reloads the head of the thread, and the replies the
            // reader paged to stay where they were.
            replies = page.parentHidden ? [] : ChannelWords.repliesRefreshed(page.posts, over: replies)
            hasMore = page.parentHidden ? false : page.hasMore
            parentHidden = page.parentHidden
            failure = nil
        } catch {
            failure = UserMessage.text(for: error)
        }
        loaded = true
    }

    private func loadMore() async {
        guard let newest = replies.last?.createdAt else { return }
        do {
            let page = try await ChannelsAPI.replies(post.id, after: newest)
            let seen = Set(replies.map(\.id))
            replies += page.posts.filter { !seen.contains($0.id) }
            hasMore = page.hasMore
        } catch {
            failure = UserMessage.text(for: error)
        }
    }

    private func toggleResolved() async {
        let resolve = post.resolvedAt == nil
        do {
            try await ChannelsAPI.setResolved(post.id, resolve)
            post.resolvedAt = resolve ? Date() : nil
            failure = nil
        } catch {
            failure = UserMessage.text(for: error)
        }
    }
}

/// A new post in a channel, or a reply in a thread.
struct ChannelComposer: View {
    enum Mode {
        case post(channelID: String)
        case reply(postID: String, channelID: String)

        /// The channel whose people «@» may name.
        var channelID: String {
            switch self {
            case .post(let channelID), .reply(_, let channelID): channelID
            }
        }
    }

    let mode: Mode
    let onSent: () -> Void

    /// Said in the form where nothing behind it says which channel it is.
    private let channelName: String?

    static let newPost = "Нова публикация"

    init(mode: Mode, starting: String = "", channelName: String? = nil, onSent: @escaping () -> Void) {
        self.mode = mode
        self.onSent = onSent
        self.channelName = channelName
        _text = State(initialValue: starting)
    }

    @State private var text: String
    /// Whoever was named with «@»; the text decides who is told
    /// (`ChannelMentions`).
    @State private var mentions: [ChannelMention] = []
    @State private var naming = false
    @State private var namedEnough = false
    @State private var asQuestion = false
    @State private var alsoToChannel = false
    @State private var sending = false
    @State private var failure: String?
    /// One key per composed message, reused when a failed send is tapped
    /// again (#676), and replaced when the text, the photo or the recording
    /// changes — an edited message is a different message.
    @State private var sendKey = UUID().uuidString
    @Environment(\.dismiss) private var dismiss
    // The display-name prompt (agri-saas #2989): nil until the server says.
    @State private var person: PersonName?
    @State private var nameDraft = ""
    @State private var savingName = false
    @State private var nameFailed = false
    /// What became of the prompt in this composer: saved, or skipped.
    @State private var nameOutcome: String?
    @State private var people = CurrentUserStore.shared
    // A photo or a voice note on a NEW post (P9.6, #598); replies carry text.
    @State private var photoItem: PhotosPickerItem?
    @State private var photo: Data?
    @State private var recorder = VoiceNoteRecorder()
    @State private var preview = VoiceNotePlayer()

    private var nameReady: Bool {
        let name = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        return !name.isEmpty && name.count <= ChannelWords.nameMax
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var hasMedia: Bool {
        if photo != nil { return true }
        if case .recorded = recorder.state { return true }
        return false
    }
    /// With a photo or a voice note the text is a caption and may be empty.
    private var ready: Bool {
        guard trimmed.count <= ChannelsAPI.maxBody, recorder.state != .recording else { return false }
        return hasMedia || !trimmed.isEmpty
    }
    private var isReply: Bool { if case .reply = mode { return true } else { return false } }

    var body: some View {
        NavigationStack {
            PageForm {
                namePrompt
                if let channelName {
                    Section { ValueRow("Канал") { Text(channelName) } }
                }
                Section {
                    TextField("Текст", text: $text, prompt: .fieldPrompt(isReply ? "Вашият отговор" : "Какво искате да споделите?"),
                              axis: .vertical)
                        .lineLimit(4...12)
                        .onChange(of: text) {
                            sendKey = UUID().uuidString
                            namedEnough = false
                        }
                    Button {
                        namedEnough = ChannelMentions.ids(in: text, mentions).count >= ChannelMentions.perPost
                        naming = !namedEnough
                    } label: {
                        Label(ChannelMentions.open, systemImage: "at")
                    }
                    .buttonStyle(.borderless)
                    .disabled(sending)
                    .accessibilityInputLabels(A11y.spokenNames(ChannelMentions.open, "Спомени", "Mention"))
                } footer: {
                    SectionFooter {
                        if namedEnough {
                            Text(ChannelMentions.full).foregroundStyle(Palette.error)
                        } else if let failure {
                            Text(failure).foregroundStyle(Palette.error)
                        } else if let counter = ChannelWords.counter(text) {
                            Text(counter)
                        } else {
                            Text("Публикациите в каналите се виждат от всички стопанства.")
                        }
                    }
                }
                if !isReply {
                    attachSection
                }
                Section {
                    if isReply {
                        Toggle("Изпрати и в канала", isOn: $alsoToChannel)
                    } else {
                        Toggle("Това е въпрос", isOn: $asQuestion)
                            .disabled(hasMedia)
                    }
                } footer: {
                    FoldedNote(isReply
                        ? "Отговорът се показва и като отделна публикация в канала."
                        : "Въпросът може да бъде отбелязан като решен от вас.")
                }
            }
            .inlineTitle(isReply ? "Отговор" : Self.newPost)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отказ") { dismiss() }
                        .disabled(sending)
                        .accessibilityInputLabels(A11y.Spoken.cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Изпрати") { Task { await send() } }
                        .disabled(!ready || sending)
                        .accessibilityInputLabels(A11y.spokenNames("Изпрати", "Send"))
                }
            }
            .sheet(isPresented: $naming) {
                ChannelMentionPicker(channelID: mode.channelID) { person in
                    (text, mentions) = ChannelMentions.naming(person, in: text, mentions)
                }
            }
            .interactiveDismissDisabled(sending || !trimmed.isEmpty || hasMedia || recorder.state == .recording)
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                photoItem = nil
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        // Re-encoded, so the original's EXIF — a farm photo's
                        // GPS above all — never leaves the phone.
                        photo = ScanPDF.compressed(image).jpegData(compressionQuality: ScanPDF.quality)
                        recorder.discard()
                    }
                }
            }
            // A different photo or recording is a different message, so it
            // gets a new key; re-sending the SAME one keeps it (#676).
            .onChange(of: photo) { sendKey = UUID().uuidString }
            .onChange(of: recorder.state) { sendKey = UUID().uuidString }
            .onDisappear {
                preview.stop()
                if !sending { recorder.discard() }
            }
            .task {
                guard !ChannelNamePrompt.isSkipped(by: people.user?.id) else { return }
                // A failed read asks nothing: the post goes out either way.
                person = try? await ChannelsAPI.profile()
            }
        }
    }

    /// One attachment: a photo, or a voice note up to 2:00 (P9.6). Choosing
    /// one replaces the other — a post carries one.
    @ViewBuilder
    private var attachSection: some View {
        Section {
            if let photo, let image = UIImage(data: photo) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .accessibilityLabel(VoiceNoteWords.photo)
                Button("Махни снимката", role: .destructive) { self.photo = nil }
                    .buttonStyle(.borderless)
                    .accessibilityInputLabels(A11y.spokenNames("Махни снимката", "Махни", "Remove photo"))
            } else {
                voiceControls
                if recorder.state != .recording, !hasMedia {
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label("Добави снимка", systemImage: "photo")
                    }
                    .accessibilityInputLabels(A11y.spokenNames("Добави снимка", "Снимка", "Photo"))
                }
            }
        } header: {
            SectionHeader("Прикачи")
        } footer: {
            SectionFooter {
                switch recorder.state {
                case .denied: Text(VoiceNoteWords.denied)
                case .failed(let reason): Text(reason).foregroundStyle(Palette.error)
                default: Text("Гласово съобщение до 2 минути или една снимка.")
                }
            }
        }
    }

    @ViewBuilder
    private var voiceControls: some View {
        switch recorder.state {
        case .recording:
            HStack {
                Label("Записва се… \(VoiceNoteWords.clock(recorder.elapsed)) / \(VoiceNoteWords.clock(VoiceNoteRecorder.limit))",
                      systemImage: "record.circle")
                    .foregroundStyle(Palette.error)
                    .monospacedDigit()
                Spacer(minLength: 12)
                Button("Спри") { recorder.stop() }
                    .buttonStyle(.borderless)
                    .accessibilityInputLabels(A11y.spokenNames("Спри", "Stop"))
            }
        case .recorded(let ms):
            HStack {
                Button {
                    preview.toggle(recorder.recordingURL.flatMap { try? Data(contentsOf: $0) })
                } label: {
                    Label(preview.playing ? "Пауза" : "Чуй записа", systemImage: preview.playing ? "pause.fill" : "play.fill")
                }
                .buttonStyle(.borderless)
                .accessibilityInputLabels(preview.playing ? A11y.spokenNames("Пауза", "Pause")
                                                          : A11y.spokenNames("Чуй записа", "Чуй", "Play"))
                Spacer(minLength: 12)
                Text(VoiceNoteWords.clock(ms: ms))
                    .monospacedDigit()
                    .foregroundStyle(Palette.secondaryText)
                    .accessibilityLabel(VoiceNoteWords.spoken(ms: ms))
            }
            Button("Изтрий записа", role: .destructive) {
                preview.stop()
                recorder.discard()
            }
            .buttonStyle(.borderless)
            .accessibilityInputLabels(A11y.spokenNames("Изтрий записа", "Изтрий", "Delete recording"))
        default:
            Button {
                Task { await recorder.start() }
            } label: {
                Label("Запиши гласово съобщение", systemImage: "mic")
            }
            .accessibilityInputLabels(A11y.spokenNames("Запиши гласово съобщение", "Запиши", "Record"))
        }
    }

    /// «Как да Ви наричаме?» before posting, while channels would show no
    /// name for this person. Optional (owner, 2026-11-12): «Не сега» posts
    /// with the farm alone. Giving the name publishes it; the hint saying
    /// where it will be seen is that consent, so it always shows.
    @ViewBuilder
    private var namePrompt: some View {
        if let nameOutcome {
            Section {
                Text(nameOutcome).font(.subheadline).foregroundStyle(Palette.secondaryText)
            }
        } else if person?.needsName == true {
            Section {
                TextField(ChannelWords.nameLabel, text: $nameDraft, prompt: .fieldPrompt(ChannelWords.namePlaceholder))
                    .textContentType(.name)
                    .submitLabel(.done)
                HStack {
                    Button(ChannelWords.nameSave) { Task { await saveName() } }
                        .disabled(!nameReady || savingName)
                        .accessibilityInputLabels(A11y.spokenNames(ChannelWords.nameSave, "Save"))
                    Spacer(minLength: 16)
                    Button(ChannelWords.nameSkip) {
                        ChannelNamePrompt.skip(by: people.user?.id)
                        nameOutcome = ChannelWords.nameSkipped
                    }
                    .foregroundStyle(Palette.secondaryText)
                    .disabled(savingName)
                    .accessibilityInputLabels(A11y.spokenNames(ChannelWords.nameSkip, "Not now"))
                }
                .buttonStyle(.borderless)
            } header: {
                SectionHeader(ChannelWords.nameTitle)
            } footer: {
                SectionFooter {
                    Text(ChannelWords.nameHint)
                    if nameFailed {
                        Text(ChannelWords.nameFailed).foregroundStyle(Palette.error)
                    } else if nameDraft.count > ChannelWords.nameMax {
                        Text("\(nameDraft.count) / \(ChannelWords.nameMax)").foregroundStyle(Palette.error)
                    }
                }
            }
        }
    }

    /// The person's own act, from this form only: never from tests, CI or
    /// A11yShots.
    private func saveName() async {
        guard nameReady, !savingName else { return }
        savingName = true
        nameFailed = false
        defer { savingName = false }
        let name = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await ChannelsAPI.setDisplayName(name)
            person = PersonName(displayName: name, published: true)
            nameOutcome = ChannelWords.nameSaved
        } catch {
            nameFailed = true
        }
    }

    private func send() async {
        guard ready, !sending else { return }
        sending = true
        failure = nil
        defer { sending = false }
        let named = ChannelMentions.ids(in: trimmed, mentions)
        do {
            switch mode {
            case .post(let channelID) where hasMedia:
                let media: ChannelMedia
                if let photo {
                    media = ChannelMedia(kind: .photo, data: photo)
                } else if let voice = recorder.media() {
                    media = voice
                } else {
                    return
                }
                try await ChannelsAPI.postMedia(channelID, media, mentioning: named, caption: trimmed,
                                                tenantSlug: FarmPath.openSlug, idempotencyKey: sendKey)
                preview.stop()
                recorder.discard()
            case .post(let channelID):
                try await ChannelsAPI.post(channelID, .init(body: trimmed, kind: asQuestion ? "QUESTION" : "POST",
                                                            tenantSlug: FarmPath.openSlug,
                                                            mentionUserIds: named.isEmpty ? nil : named),
                                           idempotencyKey: sendKey)
            case .reply(let postID, _):
                try await ChannelsAPI.reply(postID, .init(body: trimmed, alsoToChannel: alsoToChannel,
                                                           tenantSlug: FarmPath.openSlug,
                                                           mentionUserIds: named.isEmpty ? nil : named),
                                            idempotencyKey: sendKey)
            }
            onSent()
            dismiss()
        } catch {
            failure = UserMessage.text(for: error)
        }
    }
}

/// «Не сега», remembered per account on this phone, so the prompt does not
/// come back with every post. Keyed by the user, so another account here is
/// still asked; a name set on the web makes the server stop asking anyway.
enum ChannelNamePrompt {
    private static func key(_ userID: String) -> String { "channels.namePromptSkipped.\(userID)" }

    static func isSkipped(by userID: String?) -> Bool {
        guard let userID else { return false }
        return UserDefaults.standard.bool(forKey: key(userID))
    }

    static func skip(by userID: String?) {
        guard let userID else { return }
        UserDefaults.standard.set(true, forKey: key(userID))
    }
}
