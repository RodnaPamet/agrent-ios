import Foundation

/// Where an import started from «Карта» puts the parcels (owner, 2026-12-03,
/// #712): one of the farm's blocks, or a block made for the file.
///
/// ── Why the choice is the farmer's when there are several ──
///
/// The server matches a file's fields only against the block it is imported
/// INTO (`ParcelRepository.mergeParcelsForLocation`, scoped by location). A
/// file of fields that already live in another block is therefore added a
/// second time, and the chosen block's own fields are marked «извън последния
/// импорт». Nothing is deleted, but the clean-up is by hand. So a farm with
/// several blocks starts with none chosen, and «Импортирай» waits for one.
///
/// One block is chosen for the farmer: there is nothing to confuse it with.
/// None at all means «Нов блок», which is how a farm with no blocks yet gets
/// its first one from the phone.
enum SpatialImportDestination: Hashable, Sendable {
    /// One of the farm's blocks, by id.
    case block(String)
    /// A block made for this file — `POST /locations {name}` — before the
    /// upload (`SpatialImportRun`).
    case newBlock

    /// What the window starts on, from the farm's blocks: the only one when
    /// there is exactly one; «Нов блок» when there are none; nothing when
    /// there are several.
    static func initial(blocks: [Location]) -> SpatialImportDestination? {
        switch blocks.count {
        case 0: .newBlock
        case 1: .block(blocks[0].id)
        default: nil
        }
    }

    /// What is chosen: the farmer's pick while it still names something on
    /// the list, otherwise what the window starts on.
    ///
    /// The list can change under an open window — the cached copy is shown
    /// first and the fresh one replaces it — so a block the farmer has not
    /// picked follows the list, and a picked block that has left it (deleted
    /// on the web) is not kept as a choice the server would refuse.
    static func resolved(picked: SpatialImportDestination?, blocks: [Location]) -> SpatialImportDestination? {
        switch picked {
        case .newBlock?:
            return .newBlock
        case .block(let id)? where blocks.contains(where: { $0.id == id }):
            return picked
        case .block?, nil:
            return initial(blocks: blocks)
        }
    }

    // MARK: - A new block's name

    /// The server's bound on a block's name (`CreateLocationSchema`, 1–255).
    static let maxNameLength = 255

    /// The new block's name, from the file's: «Долен блок.zip» → «Долен блок».
    ///
    /// The extension goes, and with a zipped shapefile the `.shp` left inside
    /// the name too («polya.shp.zip»). Underscores become spaces, because a
    /// file named on a computer for a computer («Sever_2026.kml») is not what
    /// a farmer calls a block, and the field stays editable either way. Cut
    /// to the server's bound, so the suggestion itself is never refused.
    static func blockName(fromFile fileName: String) -> String {
        var base = (fileName as NSString).deletingPathExtension
        if (base as NSString).pathExtension.lowercased() == "shp" {
            base = (base as NSString).deletingPathExtension
        }
        return String(oneLine(base.replacing("_", with: " ")).prefix(maxNameLength))
    }

    /// «Нов блок»'s name once a file is picked, and the name to remember as
    /// the one the app filled in.
    ///
    /// The file names the block unless the farmer has. A name they typed
    /// stays whatever file they pick next. A name the app filled in, or an
    /// empty field, takes the new file's. `lastFilled` is the name the app
    /// last put in the field; `filled` comes back unchanged when the
    /// farmer's own name stays. Filled whichever block is chosen, so
    /// switching to «Нов блок» after picking the file finds the name there.
    static func name(afterPicking fileName: String, current: String,
                     lastFilled: String?) -> (name: String, filled: String?) {
        guard oneLine(current).isEmpty || current == lastFilled else { return (current, lastFilled) }
        let suggested = blockName(fromFile: fileName)
        return (suggested, suggested)
    }

    /// The name as it would be sent: on one line, and nil when there is
    /// nothing to send or more than the server takes.
    static func sendableName(_ typed: String) -> String? {
        let name = oneLine(typed)
        guard !name.isEmpty, name.count <= maxNameLength else { return nil }
        return name
    }

    /// `typed` as one line: every run of spaces and line breaks becomes one
    /// space, with none at either end.
    ///
    /// The name field WRAPS, so a long name and its prompt are never cut at
    /// the largest text sizes (#164). A wrapping field takes Return as a new
    /// line, and a paste can bring one in too. A block's name is a label on
    /// one row, here and on the web. So the field applies this rule the
    /// moment a line break arrives, and it is the rule for what is sent,
    /// measured and compared.
    static func oneLine(_ typed: String) -> String {
        typed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The farm's block with this name, if it has one.
    ///
    /// Not a refusal — the server allows two blocks of one name — but a
    /// nudge: a file for a block the farm already has belongs IN that block,
    /// where its fields are matched, rather than in a copy of it. Compared
    /// as sent (`oneLine`), so a doubled space is not a different block.
    static func existingBlock(named typed: String, in blocks: [Location]) -> Location? {
        let name = oneLine(typed)
        guard !name.isEmpty else { return nil }
        // Case only: «diacritic-insensitive» would make «й» and «и» one letter.
        return blocks.first {
            oneLine($0.name).compare(name, options: .caseInsensitive) == .orderedSame
        }
    }
}

/// Who is OFFERED a boundary import (owner, 2026-12-03, #712): a person who
/// may write in this farm, and never a mechanisator.
///
/// `mayWrite` FAILS OPEN while the farm has not said — the house rule, see
/// `CurrentUser.mayWrite` — and the server's refusal is then a sentence. A
/// mechanisator is the one role ruled out by name as well, and asked about
/// first, so one whose tier is not yet known is not offered it either. Their
/// app is one screen (#465) whose menu has no «Карта» today, and the server
/// refuses both import routes at its edge for that role (`operator_scope`);
/// a rule that rested on which screens a role can reach would break the day
/// one more became reachable.
enum SpatialImportAccess {
    static func offered(to user: CurrentUser?) -> Bool {
        guard let user else { return true }
        return !user.isOperator && user.mayWrite
    }
}
