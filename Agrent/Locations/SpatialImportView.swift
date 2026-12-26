import SwiftUI
import UniformTypeIdentifiers

/// Import parcel boundaries: into one block from its own map, or from «Карта»
/// into a block the farmer chooses or a new one (owner, 2026-12-03, #712).
///
/// ── What the server does with the file ──
///
/// It RECONCILES by geometry inside the ONE block it is given (agri-saas
/// #1135): a field that matches an existing one updates it in place, a new
/// one is added, one the file leaves out is kept and marked, and nothing is
/// deleted. This header used to say otherwise — first that the import
/// REPLACES the block's parcels, then that it duplicates them — and the
/// screen was two hours from shipping «Ще замени 14 парцела».
/// `SpatialImportFormat`'s header keeps that history. So the window promises
/// only what is true of every file, and the numbers come from the job
/// afterwards.
///
/// ── Two ways in ──
///
///   - A block's map, ☰ «Импорт на граници»: that block, fixed.
///   - «Карта»'s top-right button (#712): the window asks where the parcels
///     go — one of the farm's blocks, or «Нов блок» named from the file —
///     because the server never chooses a block and never makes one.
///     `SpatialImportDestination` says why a farm with several blocks starts
///     with none chosen.
///
/// The writes are `SpatialImportRun`'s: a new block first and once, then the
/// upload and the poll. Both ways in are offered only to a person who may
/// write, and never to a mechanisator (`SpatialImportAccess`).
struct SpatialImportView: View {
    /// What the window imports into.
    enum Target {
        /// A block's own map: that block, and what is on its map now.
        case fixed(id: String, name: String, parcelCount: Int)
        /// «Карта»: the farm's blocks to choose from, or a new one.
        case choose([Location])
    }

    let target: Target
    let onFinished: () -> Void
    private var onImported: () -> Void = {}

    /// From a block's map. `existingParcelCount` is what is on the map right
    /// now, so the warning names a real number rather than "your parcels".
    init(locationID: String, locationName: String, existingParcelCount: Int,
         onFinished: @escaping () -> Void) {
        target = .fixed(id: locationID, name: locationName, parcelCount: existingParcelCount)
        self.onFinished = onFinished
    }

    /// From «Карта», with the farm's blocks as its list shows them.
    /// `starting` is a file chosen already, from the conversation's paperclip
    /// (#911); `onImported` is called once, when its parcels are in.
    init(blocks: [Location], starting: SpatialImportFile? = nil, onImported: @escaping () -> Void = {},
         onFinished: @escaping () -> Void) {
        target = .choose(blocks)
        self.onFinished = onFinished
        self.onImported = onImported
        guard let starting else { return }
        if let stop = SpatialImportFormat.refusal(forFile: starting.name, bytes: starting.bytes.count) {
            _refusal = State(initialValue: stop)
            return
        }
        let named = SpatialImportDestination.name(afterPicking: starting.name, current: "", lastFilled: nil)
        _chosen = State(initialValue: starting)
        _newName = State(initialValue: named.name)
        _filledName = State(initialValue: named.filled)
    }

    @State private var picking = false
    @State private var chosen: SpatialImportFile?
    @State private var refusal: SpatialImportRefusal?
    /// The document picker's own failure, said under «Избери файл» so the
    /// farmer can pick again rather than having to close the window.
    @State private var pickFailure: String?
    @State private var cropType: ChartableCommodity?
    @State private var run = SpatialImportRun()
    /// The block the farmer picked. Until they pick one, the choice follows
    /// the list (`SpatialImportDestination.resolved`).
    @State private var picked: SpatialImportDestination?
    /// «Нов блок»'s name: filled in from the file's, and the farmer's to edit.
    @State private var newName = ""
    /// The name last filled in from a file. A name the farmer typed is never
    /// replaced by the next file they pick; one the app filled in is
    /// (`SpatialImportDestination.name(afterPicking:…)`).
    @State private var filledName: String?
    /// The name field has the keyboard; Return gives it back.
    @FocusState private var naming: Bool

    private var phase: SpatialImportRun.Phase { run.phase }
    private var isDone: Bool { if case .done = phase { true } else { false } }
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PageForm {
                switch phase {
                case .choosing: chooser
                case .creatingBlock, .uploading, .working, .done, .leavesOut, .failed: progress
                }
            }
            .inlineTitle("Импорт на граници")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isDone ? "Готово" : "Отказ") {
                        if isDone { onFinished() }
                        dismiss()
                    }
                    // Same button, two words, so two names.
                    .accessibilityInputLabels(isDone
                        ? A11y.Spoken.done
                        : A11y.Spoken.cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if phase == .choosing {
                        Button("Импортирай") { Task { await start() } }
                            .disabled(!isReady)
                            .accessibilityInputLabels(A11y.Spoken.importing)
                    }
                }
            }
            .fileImporter(
                isPresented: $picking,
                allowedContentTypes: Self.allowedTypes,
                allowsMultipleSelection: false
            ) { result in choose(result) }
            .onChange(of: isDone) { _, done in if done { onImported() } }
            // Said aloud as well: «Импортирай» left the bar while the block
            // was asked for, and the choices came back under VoiceOver's
            // finger with the reason as one row among them.
            .onChange(of: run.notMade) { _, notMade in
                guard let notMade, case .choose(let blocks) = target else { return }
                AccessibilityNotification.Announcement(notMade.text(blocksToChoose: !blocks.isEmpty)).post()
            }
        }
    }

    // MARK: - Where the parcels go

    private var destination: SpatialImportDestination? {
        switch target {
        case .fixed(let id, _, _): .block(id)
        case .choose(let blocks): SpatialImportDestination.resolved(picked: picked, blocks: blocks)
        }
    }

    /// What the run is asked to do, or nil while something is missing: a
    /// block, or a name a new one can be made with.
    private var runTarget: SpatialImportRun.Target? {
        switch destination {
        case .block(let id)?: .block(id: id)
        case .newBlock?: SpatialImportDestination.sendableName(newName).map { .newBlock(name: $0) }
        case nil: nil
        }
    }

    private var isReady: Bool { chosen != nil && runTarget != nil }

    /// The picker's selection is the resolved choice, so the one block shows
    /// as chosen; a pick is the farmer's from then on.
    private var destinationChoice: Binding<SpatialImportDestination?> {
        Binding(get: { destination }, set: { picked = $0 })
    }

    // MARK: - Choosing

    @ViewBuilder
    private var chooser: some View {
        fileSection
        if case .choose(let blocks) = target {
            destinationSection(blocks)
        }
        cropSection
        if let effect {
            Section {
                // ADDS. The word is the whole point — see this type's header
                // for the warnings that were nearly shipped instead.
                Label(effect, systemImage: "arrow.triangle.2.circlepath")
                    .font(.footnote)
            }
        }
    }

    private var fileSection: some View {
        Section {
            Button {
                picking = true
            } label: {
                Label(chosen == nil ? "Избери файл" : "Избери друг файл",
                      systemImage: "doc.badge.plus")
            }
            // The window's first step, so sayable on an en_BG phone too.
            .accessibilityInputLabels(chosen == nil ? A11y.Spoken.chooseFile : A11y.Spoken.chooseAnotherFile)

            if let chosen {
                ValueRow(chosen.name) {
                    Text("\(Num.text(Double(chosen.bytes.count) / (1024 * 1024))) MB")
                        .foregroundStyle(Palette.secondaryText)
                }
                .accessibilityLabel(A11y.sentence([chosen.name, chosen.format.label]))
            }

            if let text = refusal?.text ?? pickFailure {
                RefusalNote(text: text, icon: "exclamationmark.triangle")
            }
        } header: {
            SectionHeader("Файл")
        } footer: {
            SectionFooter {
                // A shapefile is `.shp` plus `.dbf` plus `.shx` at minimum, so the
                // bare `.shp` a farmer sees in a folder is not what the server
                // needs. Said here rather than discovered from a refusal.
                Text("Shapefile се качва като .zip с всички части. Приемат се "
                     + "и .kml/.kmz и .geojson.")
            }
        }
    }

    @ViewBuilder
    private func destinationSection(_ blocks: [Location]) -> some View {
        Section {
            // A menu, as «Култура» is: a farm's blocks are a handful, and
            // `.navigationLink` pushes a page the system draws on its grouped
            // grey, which nothing here reaches (#164).
            MenuPicker("Блок", english: "Block", selection: destinationChoice,
                       value: destinationLabel(blocks)) {
                // «Изберете», ticked, while nothing is chosen: a selection
                // with no option of its own leaves the picker undefined.
                if destination == nil {
                    Text(Self.chooseBlock).tag(SpatialImportDestination?.none)
                }
                ForEach(blocks) { block in
                    Text(block.name).tag(Optional(SpatialImportDestination.block(block.id)))
                }
                Text(Self.newBlock).tag(Optional(SpatialImportDestination.newBlock))
            }

            // The block was certainly not made: refused, or never sent
            // (`SpatialImportRun.NotMade`). The window is the farmer's again
            // with the file still chosen, and the reason sits beside the
            // choice it is about. Only while that choice is «Нов блок»: a
            // block picked since is the way on, taken.
            if destination == .newBlock, let notMade = run.notMade {
                RefusalNote(text: notMade.text(blocksToChoose: !blocks.isEmpty),
                            icon: "exclamationmark.triangle")
            }
        } footer: {
            SectionFooter {
                if blocks.isEmpty {
                    // About this farm, so in sight; the other explains the menu.
                    Text("Стопанството още няма блокове. Парцелите ще влязат в нов блок.")
                } else {
                    FoldedNote("Изберете блока, в който са парцелите от файла. Ако са нови, изберете «Нов блок».")
                }
            }
        }

        if destination == .newBlock {
            nameSection(blocks)
        }
    }

    /// «Нов блок»'s name, under a title of its own.
    ///
    /// ── Titled and wrapping, as «Заглавие» on a task is ──
    ///
    /// It was a bare row in «Блок». Once a file filled it in, the row showed
    /// only a name, «Sever 2026», with nothing to say what that was or that
    /// it could be changed. It was also one line. Scaled from a capture at
    /// the default size, its prompt at AX5 is about 464 pt for a row of
    /// about 357 pt on the largest phone, so the prompt was cut there, and a
    /// name of more than a dozen letters ran out of sight (#164). So it has
    /// its own title, and it WRAPS, with `promptRoom` giving the prompt its
    /// lines. A wrapping field takes Return as a new line, and a block's name
    /// is one line: Return is «Готово» here, as it is the Search key in
    /// `SearchField`, and a line break pasted in becomes a space.
    private func nameSection(_ blocks: [Location]) -> some View {
        Section {
            TextField("Име на блока", text: $newName,
                      prompt: .fieldPrompt(Self.namePrompt), axis: .vertical)
                .promptRoom(Self.namePrompt)
                .textInputAutocapitalization(.sentences)
                .submitLabel(.done)
                .focused($naming)
                .onChange(of: newName) { _, typed in
                    // Only on a line break: on every keystroke the rule would
                    // also take the space typed before the next word.
                    guard typed.contains(where: \.isNewline) else { return }
                    newName = SpatialImportDestination.oneLine(typed)
                    naming = false
                }
                // Named outright: with a prompt, the title reached
                // VoiceOver as nothing at all (A11yShots found the field
                // by its placeholder only), so a filled-in name was read
                // with nothing to say what it was. As `FieldRow` does.
                .accessibilityLabel("Име на блока")
                .accessibilityInputLabels(A11y.Spoken.blockName)
        } header: {
            SectionHeader("Име на блока")
        } footer: {
            SectionFooter {
                if let note = nameNote(blocks) {
                    note
                }
            }
        }
    }

    /// What the menu row shows for the choice.
    private func destinationLabel(_ blocks: [Location]) -> String {
        switch destination {
        case .block(let id)?: blocks.first { $0.id == id }?.name ?? Self.chooseBlock
        case .newBlock?: Self.newBlock
        case nil: Self.chooseBlock
        }
    }

    /// A name too long to send, or one the farm already has a block of —
    /// only the first stops the import. Measured as it would be sent.
    private func nameNote(_ blocks: [Location]) -> Text? {
        let typed = SpatialImportDestination.oneLine(newName)
        if typed.count > SpatialImportDestination.maxNameLength {
            return Text("Името е твърде дълго. До \(SpatialImportDestination.maxNameLength) знака.")
                .foregroundStyle(Palette.error)
        }
        if let same = SpatialImportDestination.existingBlock(named: typed, in: blocks) {
            return Text("Вече има блок «\(same.name)». Ако парцелите са негови, изберете го от списъка.")
                .foregroundStyle(Palette.warning)
        }
        return nil
    }

    private var cropSection: some View {
        Section {
            // A menu: five options, and `.navigationLink` pushed a page the
            // system draws on its grouped grey, which no modifier here
            // reaches (#164).
            MenuPicker("Култура", english: "Crop", selection: $cropType,
                       value: cropType?.label ?? Self.mixedCrops) {
                Text(Self.mixedCrops).tag(ChartableCommodity?.none)
                ForEach(ChartableCommodity.allCases.filter { !$0.isInput }) { crop in
                    Text(crop.label).tag(Optional(crop))
                }
            }
        } footer: {
            FoldedNote("Записва се на всеки импортиран парцел. Може да се смени после.")
        }
    }

    /// What the import will do, named for its block — once there is one.
    private var effect: String? {
        switch destination {
        case .block(let id)?:
            let (name, count) = facts(id)
            return count > 0
                ? "Импортът обновява съществуващите парцели на «\(name)», "
                  + "добавя новите и не изтрива нищо. Сега там има "
                  + "\(Plural.bg(count, "парцел", "парцела"))."
                : "Импортът добавя парцелите от файла към «\(name)»."
        case .newBlock?:
            return SpatialImportDestination.sendableName(newName)
                .map { "Импортът създава блок «\($0)» и добавя в него парцелите от файла." }
                ?? "Импортът създава нов блок и добавя в него парцелите от файла."
        case nil:
            return nil
        }
    }

    /// A block's name and parcel count, from wherever this window was told
    /// them. Zero while a count is unknown, which says only that the import
    /// adds — true either way.
    private func facts(_ id: String) -> (name: String, parcels: Int) {
        switch target {
        case .fixed(_, let name, let count):
            (name, count)
        case .choose(let blocks):
            blocks.first { $0.id == id }.map { ($0.name, $0.parcelCount ?? 0) } ?? ("", 0)
        }
    }

    // MARK: - Working

    @ViewBuilder
    private var progress: some View {
        Section {
            switch phase {
            case .choosing:
                EmptyView()

            case .creatingBlock:
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Създава се блокът…")
                }

            case .uploading:
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Качва се…")
                }

            case .working(_, let stage):
                HStack(spacing: 8) {
                    ProgressView()
                    Text(stage.text)
                }

            case .done(let details):
                Label("Импортът завърши.", systemImage: "checkmark.circle")
                    .foregroundStyle(Palette.Gold.text)

                // THE NUMBERS COME FROM THE JOB, not from the sheet's guess.
                //
                // A pre-upload screen cannot know the split before the server
                // has parsed anything — which is how two earlier versions of
                // the warning above came to promise the wrong thing. Once the
                // job has run, the split is a fact and is worth stating: a
                // farmer who re-imports a corrected file wants to know how
                // much of it matched what was already there.
                //
                // «Обновени» and «нови» sum to what the FILE contained.
                // «Извън файла» is deliberately not added to them: those
                // parcels were already here and the file did not mention
                // them, so counting them as imported would report more than
                // arrived.
                if run.createdBlock != nil || details != nil {
                    VStack(alignment: .leading, spacing: 2) {
                        if let block = run.createdBlock {
                            Text("Блокът «\(block.name)» е създаден.")
                        }
                        if let details {
                            Text("Обновени \(details.matched), нови \(details.created).")
                            if details.flagged > 0 {
                                Text(Plural.bg(details.flagged,
                                               "парцел не е във файла и е запазен",
                                               "парцела не са във файла и са запазени"))
                                    .foregroundStyle(Palette.warning)
                            }
                        }
                    }
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
                }

            case .leavesOut(let question):
                Label(question, systemImage: "questionmark.circle")
                    .foregroundStyle(Palette.warning)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Импортирай въпреки това") { Task { await run.goOn(changed: onFinished) } }
                    .accessibilityInputLabels(A11y.spokenNames("Импортирай въпреки това", "Импортирай", "Import anyway"))
                Text("Ако продължите, те остават, но се отбелязват като липсващи във файла.")
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Palette.error)
                    .fixedSize(horizontal: false, vertical: true)
                // The block exists although its parcels did not arrive, and
                // the list behind already shows it. Said, so the next try goes
                // INTO it rather than making a second one. A create that got
                // no answer may have made it: said too, while the list behind
                // re-reads (`SpatialImportRun`'s header).
                if let block = run.createdBlock {
                    Text("Блокът «\(block.name)» е създаден. Изберете го при следващия импорт.")
                        .font(.footnote)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let name = run.unconfirmedBlock {
                    Text("Блокът «\(name)» може вече да е създаден. Ако е в списъка, "
                         + "изберете го при следващия импорт.")
                        .font(.footnote)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } footer: {
            SectionFooter {
                if case .working = phase {
                    // The parse never runs on the request thread and the map must
                    // not be refreshed until the job reports finished — so the
                    // screen says why it is still here.
                    Text("Границите се обработват на сървъра. Картата се "
                         + "обновява, когато приключи.")
                }
            }
        }
    }

    // MARK: - Actions

    /// Every accepted extension, as UTIs.
    ///
    /// `.zip` and `.json` resolve to system types; `.kml`, `.kmz` and
    /// `.geojson` do not reliably, so they are declared by filename extension.
    /// A picker that silently offered fewer kinds than the server accepts
    /// would be a refusal with no message at all.
    private static var allowedTypes: [UTType] {
        var types: [UTType] = [.zip, .json]
        for ext in ["kml", "kmz", "geojson"] {
            if let type = UTType(filenameExtension: ext) { types.append(type) }
        }
        return types
    }

    private func choose(_ result: Result<[URL], Error>) {
        chosen = nil
        refusal = nil
        pickFailure = nil
        guard case .success(let urls) = result, let url = urls.first else {
            if case .failure(let error) = result {
                pickFailure = UserMessage.text(for: error)
            }
            return
        }

        // SECURITY SCOPE. A document-picker URL is not readable without it,
        // and the failure is a permissions error rather than a missing file —
        // which reads as a bug in the app.
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let name = url.lastPathComponent
        guard let data = try? Data(contentsOf: url) else {
            refusal = .empty
            return
        }

        // Checked on the BYTES actually read, not on the filesystem's declared
        // size: those differ for a cloud file that has not been downloaded,
        // and the server enforces its cap on what arrives.
        if let stop = SpatialImportFormat.refusal(forFile: name, bytes: data.count) {
            refusal = stop
            return
        }
        guard let format = SpatialImportFormat.forFile(named: name) else { return }
        chosen = SpatialImportFile(name: name, bytes: data, format: format)
        let named = SpatialImportDestination.name(afterPicking: name, current: newName, lastFilled: filledName)
        newName = named.name
        filledName = named.filled
    }

    private func start() async {
        guard let chosen, let runTarget else { return }
        // `onFinished` re-reads what is behind the window: after a new block
        // is made, and when the job finishes — never on the 202.
        await run.start(runTarget, file: chosen, cropType: cropType?.rawValue, changed: onFinished)
    }

    /// «Култура»'s no-crop option, and the row's value while it is chosen.
    private static let mixedCrops = "Смесени / по-късно"
    private static let newBlock = "Нов блок"
    private static let chooseBlock = "Изберете"
    private static let namePrompt = "Име на новия блок"
}
