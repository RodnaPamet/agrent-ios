import Foundation

/// A correction the assistant prepared (#907, agri-saas #3891): one record,
/// and the fields the person asked to change. The phone opens the record's
/// own edit form with them filled in and marked; nothing is changed until
/// the person saves it there.
extension AssistantProposal {
    /// The records this build can open for a correction. One by one, as the
    /// phone gets their forms: the server names a kind only to an app that
    /// asked for it (`requestHeader`).
    enum ChangeSubject: String, CaseIterable, Sendable {
        case task, expense, product, listing
        case stockCount = "stock_count"
        case diaryRecord = "diary_record"
    }

    struct ChangeFields: Decodable, Equatable, Sendable {
        let subject: ChangeSubject
        let recordID: String
        /// The record in words, for the button: «Пръскане на Север».
        let label: String
        /// What a product or a lot is counted in, for the words beside a number.
        let unitSymbol: String?
        let changes: [FieldChange]
        /// A diary record's: which of the two correction forms it has.
        let recordKind: RecordKind?

        enum RecordKind: String, Sendable { case treatment, activity }

        private enum CodingKeys: String, CodingKey {
            case subject, label, unitSymbol, changes, recordKind
            case recordID = "recordId"
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let name = try c.decode(String.self, forKey: .subject)
            guard let subject = ChangeSubject(rawValue: name) else {
                throw DecodingError.dataCorruptedError(forKey: .subject, in: c, debugDescription: "No form for it")
            }
            self.subject = subject
            recordID = try c.decode(String.self, forKey: .recordID)
            label = try c.decode(String.self, forKey: .label)
            unitSymbol = try c.decodeIfPresent(String.self, forKey: .unitSymbol)
            changes = try c.decode([FieldChange].self, forKey: .changes)
            recordKind = try c.decodeIfPresent(String.self, forKey: .recordKind).flatMap(RecordKind.init(rawValue:))
            // Without it the wrong form could open, and the server refuse it.
            if subject == .diaryRecord, recordKind == nil {
                throw DecodingError.dataCorruptedError(forKey: .recordKind, in: c, debugDescription: "No form for it")
            }
        }
    }

    /// One field: what the record held when the assistant read it, and what
    /// it should hold.
    struct FieldChange: Decodable, Equatable, Sendable {
        /// The server's name for the field (`change-draft.ts`).
        let field: String
        /// nil when the assistant was not told what stands there now — a
        /// person, a description. The form then has nothing to compare with.
        let from: Value?
        /// nil for a change that is not one value (parcels added).
        let to: Value?
        /// A person's name as it was said; `to` is then their id.
        let said: String?
        /// `addParcels` and `removeParcels`, which carry no single value.
        let parcels: [NamedRecord]?

        private enum CodingKeys: String, CodingKey { case field, from, to, said, parcels }

        init(field: String, from: Value? = nil, to: Value? = nil, said: String? = nil,
             parcels: [NamedRecord]? = nil) {
            self.field = field
            self.from = from
            self.to = to
            self.said = said
            self.parcels = parcels
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            field = try c.decode(String.self, forKey: .field)
            // Not `decodeIfPresent`: an explicit null EMPTIES the field, and
            // an absent key says nothing about it. The two must not meet.
            from = c.contains(.from) ? try c.decode(Value.self, forKey: .from) : nil
            to = c.contains(.to) ? try c.decode(Value.self, forKey: .to) : nil
            said = try c.decodeIfPresent(String.self, forKey: .said)
            parcels = try c.decodeIfPresent([NamedRecord].self, forKey: .parcels)
        }
    }

    /// What a field holds: words, a number, or nothing.
    enum Value: Decodable, Equatable, Sendable {
        case text(String)
        case number(Decimal)
        case empty

        init(from decoder: any Decoder) throws {
            let c = try decoder.singleValueContainer()
            if c.decodeNil() {
                self = .empty
            } else if let text = try? c.decode(String.self) {
                self = .text(text)
            } else {
                self = .number(try c.decode(Decimal.self))
            }
        }

        /// The words, "" for nothing, nil for a number.
        var text: String? {
            switch self {
            case .text(let text): text
            case .empty: ""
            case .number: nil
            }
        }
    }
}
