import MapKit
import SwiftUI
import XCTest
@testable import Agrent

// The parcel map's search by number (#711, owner 2026-12-03). Synthetic
// numbers only: ЕКАТТЕ 00000 names no settlement (the repo is public).

/// A square inside the fixture farm's made-up bounds; no parcel anywhere.
private let square = ParcelGeometry(type: "MultiPolygon", coordinates: [[[
    [25.11, 42.51], [25.12, 42.51], [25.12, 42.52], [25.11, 42.52], [25.11, 42.51],
]]])

private func parcel(_ id: String, name: String, cadastral: String? = nil, nickname: String? = nil,
                    drawn: Bool = true) -> Parcel {
    Parcel(id: id, name: name, displayName: nickname, cropType: nil, areaHa: 1, geometry: drawn ? square : nil,
           soilType: nil, cadastralId: cadastral, ekatte: nil, hasActiveLease: nil, absentFromImportAt: nil)
}

private func candidate(_ parcel: Parcel, in block: String = "loc_a", named name: String = "Блок А") -> FarmCandidate {
    FarmCandidate(parcel: parcel, blockID: block, blockName: name)
}

private func national(_ upi: String) -> CadastreParcel {
    CadastreParcel(upi: upi, ekatte: "00000", geometry: square)
}

// MARK: - Reading what was typed

final class CadastreQueryTests: XCTestCase {

    /// A number written with dashes is the dotted number (owner, 2026-12-06,
    /// #731): typed «00000-8360-729», the search never reached the cadastre,
    /// which takes dots only.
    func testANumberWrittenWithDashesIsTheDottedNumber() {
        XCTAssertEqual(CadastreQuery.numbers(in: "00000-8360-729"), ["00000.8360.729"])
        XCTAssertTrue(CadastreQuery.isCadastralNumber(CadastreQuery.numbers(in: "00000-1-1")[0]),
                      "so it is looked up in the cadastre")
        XCTAssertEqual(CadastreQuery.numbers(in: "00000-1-1 00000.1.1"), ["00000.1.1"], "one parcel, asked once")
        XCTAssertEqual(CadastreQuery.dotted("00000-13"), "00000.13", "a field number of two parts too")
        // Positive controls: a name with a dash in it is not a number.
        XCTAssertEqual(CadastreQuery.numbers(in: "SYNTH-1"), ["SYNTH-1"])
        XCTAssertEqual(CadastreQuery.dotted("Север-2"), "Север-2")
        XCTAssertEqual(CadastreQuery.dotted("12-"), "12-", "a dangling dash is not a part")
        XCTAssertEqual(CadastreQuery.dotted("1346"), "1346")
    }

    func testNewLinesSpacesSemicolonsAndCommasSeparate() {
        XCTAssertEqual(CadastreQuery.numbers(in: "00000.1.1\n00000.2.2; 00000.3.3 SYNTH-1, 15"),
                       ["00000.1.1", "00000.2.2", "00000.3.3", "SYNTH-1", "15"])
    }

    /// A Bulgarian keypad's decimal key is a comma, so a whole number typed
    /// with commas is ONE number, taken out before the commas separate.
    func testAWholeNumberWrittenWithCommasIsOne() {
        XCTAssertEqual(CadastreQuery.numbers(in: "00000,12,34"), ["00000.12.34"])
        XCTAssertEqual(CadastreQuery.numbers(in: "00000,1,1,00000,2,2"), ["00000.1.1", "00000.2.2"])
        XCTAssertEqual(CadastreQuery.numbers(in: "00000.12,34"), ["00000.12.34"], "dots and commas mixed")
        // Positive control: a comma still separates everything else.
        XCTAssertEqual(CadastreQuery.numbers(in: "SYNTH-1,SYNTH-2"), ["SYNTH-1", "SYNTH-2"])
    }

    func testTheTypedOrderIsKept() {
        XCTAssertEqual(CadastreQuery.numbers(in: "SYNTH-2 00000,4,4\nSYNTH-1; 00000.3.3"),
                       ["SYNTH-2", "00000.4.4", "SYNTH-1", "00000.3.3"])
    }

    func testARepeatCountsOnceAtItsFirstPlace() {
        XCTAssertEqual(CadastreQuery.numbers(in: "00000.1.1 synth-1 00000,1,1 SYNTH-1"), ["00000.1.1", "synth-1"])
    }

    /// Nothing reads a number as a number: «00012» is not «12».
    func testLeadingZerosAreKept() {
        XCTAssertEqual(CadastreQuery.numbers(in: "00012.0034.0056"), ["00012.0034.0056"])
        XCTAssertTrue(CadastreQuery.isCadastralNumber("00012.0034.0056"))
    }

    func testFullWidthDotsQuotesAndAFinalStopAreTidied() {
        XCTAssertEqual(CadastreQuery.numbers(in: "00000．1．1"), ["00000.1.1"])
        XCTAssertEqual(CadastreQuery.numbers(in: "«SYNTH-1». №00000.2.2."), ["SYNTH-1", "00000.2.2"])
    }

    /// Six digits are no ЕКАТТЕ, and a number never starts inside a longer one.
    func testOnlyFiveDigitsStartAWholeNumber() {
        XCTAssertEqual(CadastreQuery.numbers(in: "123456,1,1"), ["123456", "1"])
        XCTAssertEqual(CadastreQuery.numbers(in: "123456.1.1"), ["123456.1.1"])
        XCTAssertFalse(CadastreQuery.isCadastralNumber("123456.1.1"))
    }

    /// An import keeps what its file held, so a dotted number of four parts
    /// stays whole — a farm parcel may carry it — but only three parts go to
    /// the national cadastre.
    func testADottedNumberOfMorePartsStaysWhole() {
        XCTAssertEqual(CadastreQuery.numbers(in: "00000.1.1.5"), ["00000.1.1.5"])
        XCTAssertFalse(CadastreQuery.isCadastralNumber("00000.1.1.5"))
    }

    func testWhatACadastralNumberIs() {
        XCTAssertTrue(CadastreQuery.isCadastralNumber("00000.1.1"))
        XCTAssertFalse(CadastreQuery.isCadastralNumber("0000.1.1"))
        XCTAssertFalse(CadastreQuery.isCadastralNumber("00000.1"))
        XCTAssertFalse(CadastreQuery.isCadastralNumber("00000.a.1"))
        XCTAssertFalse(CadastreQuery.isCadastralNumber("SYNTH-1"))
    }

    /// A number typed wrong is digits and dots, two dots or more. A number
    /// of two parts is the shape of a farm's own «Поле №», not a mistake.
    func testWhatAMalformedNumberIs() {
        for wrong in ["0000.1.1", "00000.1.1.5", "123456.1.1", "00000..1"] {
            XCTAssertTrue(CadastreQuery.isMalformedNumber(wrong), wrong)
        }
        for word in ["00000.1.1", "00000.13", "1234", "00000-19", "SYNTH.1.1", "Север"] {
            XCTAssertFalse(CadastreQuery.isMalformedNumber(word), word)
        }
    }

    func testNothingTypedIsNothing() {
        XCTAssertEqual(CadastreQuery.numbers(in: "  ;, \n "), [])
    }

    /// The search field: one line break typed is the Return key and
    /// searches; a paste of several lines keeps them apart and does not.
    func testReturnSearchesAndAPasteOfLinesKeepsThemApart() {
        let returned = SearchField.separating(old: "00000.1.1", new: "00000.1.1\n")
        XCTAssertEqual(returned?.text, "00000.1.1")
        XCTAssertEqual(returned?.submits, true)
        XCTAssertEqual(SearchField.separating(old: "ab", new: "a\nb")?.submits, true, "Return mid-line")

        let pasted = SearchField.separating(old: "", new: "00000.1.1\n00000.1.2\r\n  00000.1.3\n")
        XCTAssertEqual(pasted?.text, "00000.1.1; 00000.1.2; 00000.1.3")
        XCTAssertEqual(pasted?.submits, false)
        XCTAssertEqual(CadastreQuery.numbers(in: pasted?.text ?? ""), ["00000.1.1", "00000.1.2", "00000.1.3"])

        let added = SearchField.separating(old: "00000.1.1", new: "00000.1.1\n00000,1,2")
        XCTAssertEqual(added?.text, "00000.1.1; 00000,1,2")
        XCTAssertEqual(CadastreQuery.numbers(in: added?.text ?? ""), ["00000.1.1", "00000.1.2"])
        XCTAssertNil(SearchField.separating(old: "a", new: "ab"), "no line break, nothing to do")
    }
}

// MARK: - Matching the farm, as the assistant does

final class CadastreMatchTests: XCTestCase {

    /// agri-saas `place.ts`: the cadastral number, the «Поле №» and the
    /// nickname all count whole; here they are also weighed in that order.
    func testTheCadastralNumberThenTheFieldNumberThenTheNickname() {
        let byNickname = candidate(parcel("p3", name: "SYNTH-9", nickname: "00000.1.1"))
        let byName = candidate(parcel("p2", name: "00000.1.1"))
        let byNumber = candidate(parcel("p1", name: "SYNTH-1", cadastral: "00000.1.1"))
        XCTAssertEqual(CadastreQuery.farmHits(for: "00000.1.1", in: [byNickname, byName, byNumber]).map(\.parcel.id),
                       ["p1", "p2", "p3"])
    }

    func testSpacesInTheStoredNumberDoNotCount() {
        let stored = candidate(parcel("p1", name: "SYNTH-1", cadastral: " 00000. 1.1 "))
        XCTAssertEqual(CadastreQuery.farmHits(for: "00000.1.1", in: [stored]).map(\.parcel.id), ["p1"])
    }

    func testLeadingZerosAreSignificant() {
        let stored = candidate(parcel("p1", name: "SYNTH-1", cadastral: "00000.1.1"))
        XCTAssertEqual(CadastreQuery.farmHits(for: "00000.01.1", in: [stored]), [])
        XCTAssertEqual(CadastreQuery.farmHits(for: "00000.1.1", in: [stored]).count, 1, "positive control")
    }

    /// A part only when nothing matched whole, and only of the «Поле №» or
    /// the nickname — never of the cadastral number, as for the assistant.
    func testAPartOnlyWhenNothingIsWholeAndNeverOfTheCadastralNumber() {
        let numbered = candidate(parcel("p1", name: "SYNTH-12", cadastral: "00000.12.1"))
        let nicknamed = candidate(parcel("p2", name: "Поле 7", nickname: "Нивата до реката"))
        XCTAssertEqual(CadastreQuery.farmHits(for: "synth", in: [numbered, nicknamed]).map(\.parcel.id), ["p1"])
        XCTAssertEqual(CadastreQuery.farmHits(for: "реката", in: [numbered, nicknamed]).map(\.parcel.id), ["p2"])
        XCTAssertEqual(CadastreQuery.farmHits(for: "00000.12", in: [numbered, nicknamed]), [],
                       "a part of a cadastral number is not a match")
        // A whole hit outranks every part.
        let whole = candidate(parcel("p3", name: "SYNTH"))
        XCTAssertEqual(CadastreQuery.farmHits(for: "synth", in: [numbered, whole]).map(\.parcel.id), ["p3"])
    }

    /// A typed WHOLE number names one parcel or none. A «Поле №» holding a
    /// longer number is another parcel, so it is no part-match: the number
    /// goes to the national cadastre, which has the one typed.
    func testAWholeNumberIsNeverFoundInPart() {
        let longer = candidate(parcel("p1", name: "00000.8360.729"))
        XCTAssertEqual(CadastreQuery.farmHits(for: "00000.8360.72", in: [longer]), [])
        XCTAssertEqual(CadastreQuery.farmHits(for: "00000.8360.729", in: [longer]).map(\.parcel.id), ["p1"],
                       "positive control: the whole number")
        XCTAssertEqual(CadastreQuery.farmHits(for: "8360.72", in: [longer]).map(\.parcel.id), ["p1"],
                       "a part that is not a whole number still finds it")
        let more = candidate(parcel("p2", name: "00000.8360.72.15"))
        XCTAssertEqual(CadastreQuery.farmHits(for: "00000.8360.72.1", in: [more]), [], "nor one of more parts")
    }

    /// One fold of the farm serves every number: the same hits as one
    /// number at a time, and an entry for a number that found nothing.
    func testTheFarmIsFoldedOnceForEveryNumber() {
        let farm = [candidate(parcel("p1", name: "SYNTH-1", cadastral: "00000.1.1")),
                    candidate(parcel("p2", name: "Поле 7", nickname: "Нивата до реката"))]
        let typed = ["00000.1.1", "реката", "synth", "SYNTH-9"]
        let together = CadastreQuery.farmHits(for: typed, in: farm)
        for number in typed {
            XCTAssertEqual(together[number], CadastreQuery.farmHits(for: number, in: farm), number)
        }
        XCTAssertEqual(together["00000.1.1"]?.map(\.parcel.id), ["p1"], "positive control")
        XCTAssertEqual(together["SYNTH-9"], [])
    }

    /// The folds are written by hand now, step for step the assistant's.
    func testFoldingAsTheAssistantFolds() {
        XCTAssertEqual(CadastreQuery.fold("  Имот   «SYNTH-1» "), "synth-1")
        XCTAssertEqual(CadastreQuery.fold("Нивата"), "нивата", "a word alone is a name, not a prefix")
        XCTAssertEqual(CadastreQuery.fold("БЛОКА\tСевер\n"), "север", "the longer word, any whitespace")
        XCTAssertEqual(CadastreQuery.fold("Нивата до „реката“"), "до реката")
        XCTAssertEqual(CadastreQuery.fold("«Блок» Север"), "блок север",
                       "a quoted word is no prefix: the quotes go after it is looked for")
        XCTAssertEqual(CadastreQuery.fold("«»"), "")
        XCTAssertEqual(CadastreQuery.compact(" 00000. 1.1 "), "00000.1.1")
        XCTAssertEqual(CadastreQuery.compact("00000.1.1\t\n"), "00000.1.1")
    }
}

// MARK: - What a search shows

final class CadastreOutcomeTests: XCTestCase {

    private func outcome(_ typed: [String], _ candidates: [FarmCandidate],
                         national: NationalAnswer = .notAsked, incomplete: Bool = false) -> CadastreOutcome {
        var farm: [String: [FarmCandidate]] = [:]
        for number in typed { farm[number] = CadastreQuery.farmHits(for: number, in: candidates) }
        return CadastreOutcome(typed: typed, farm: farm, national: national, farmIncomplete: incomplete)
    }

    /// Two numbers naming one parcel — its cadastral number and its «Поле №»
    /// — count once, at the first; the target button would otherwise be
    /// trapped between the two copies.
    func testTwoNumbersForOneParcelCountOnceInTheTypedOrder() {
        let one = candidate(parcel("p1", name: "SYNTH-1", cadastral: "00000.1.1"))
        let two = candidate(parcel("p2", name: "SYNTH-2"))
        let found = outcome(["SYNTH-2", "00000.1.1", "synth-1"], [one, two])
        XCTAssertEqual(found.results.map(\.id), ["parcel:p2", "parcel:p1"])
        XCTAssertEqual(found.results.map(\.typed), ["SYNTH-2", "00000.1.1"])
    }

    func testAPartFindsSeveralTheOpenBlockFirst() {
        let open = candidate(parcel("p9", name: "SYNTH-9"))
        let other = candidate(parcel("p1", name: "SYNTH-1"), in: "loc_b", named: "Блок Б")
        XCTAssertEqual(outcome(["synth"], [open, other]).results.map(\.id), ["parcel:p9", "parcel:p1"])
    }

    /// A parcel of another block is found, drawn as a result, and says its
    /// block: the map shows one block at a time.
    func testAnotherBlocksParcelSaysItsBlock() throws {
        let other = candidate(parcel("p1", name: "SYNTH-1", cadastral: "00000.1.1"), in: "loc_b", named: "Блок Б")
        let result = try XCTUnwrap(outcome(["00000.1.1"], [other]).results.first)
        XCTAssertEqual(result.label, "00000.1.1")
        XCTAssertEqual(result.place, ["SYNTH-1", "Блок Б"])
        XCTAssertEqual(result.found?.isFarms, true)
        XCTAssertEqual(result.found?.label, "00000.1.1")
        XCTAssertNotNil(result.region)
    }

    func testTheCadastreFillsInWhatTheFarmDoesNotHave() {
        let own = candidate(parcel("p1", name: "SYNTH-1", cadastral: "00000.1.1"))
        var answer = NationalAnswer(asked: true)
        answer.add(CadastreLookup(parcels: [national("00000.2.5")], notFound: ["00000.9.9"]))
        let found = outcome(["00000.9.9", "00000.2.5", "00000.1.1"], [own], national: answer)
        XCTAssertEqual(found.results.map(\.id), ["upi:00000.2.5", "parcel:p1"])
        XCTAssertEqual(found.results.first?.found?.isFarms, false, "the cadastre's is dashed")
        XCTAssertEqual(found.notFound, ["00000.9.9"])
        XCTAssertEqual(found.unchecked, [])
        XCTAssertNil(found.problem)
    }

    /// Where it came from, not a claim about the farm: the farm's own field
    /// with no number stored comes back from the cadastre too.
    func testTheCadastresParcelSaysWhereItCameFrom() throws {
        var answer = NationalAnswer(asked: true)
        answer.add(CadastreLookup(parcels: [national("00000.2.5")]))
        let result = try XCTUnwrap(outcome(["00000.2.5"], [], national: answer).results.first)
        XCTAssertEqual(result.place, ["от кадастъра"])
        XCTAssertEqual(result.found?.spoken, "Намерен: 00000.2.5, от кадастъра.")
        XCTAssertFalse(result.parts.contains { $0.contains("стопанството") })
    }

    /// A parcel the cadastre sends as several features is ONE result, every
    /// piece in its outline: drawn whole and framed whole.
    func testAParcelSentInPiecesIsOneResult() throws {
        let east = ParcelGeometry(type: "MultiPolygon", coordinates: [[[
            [25.13, 42.51], [25.14, 42.51], [25.14, 42.52], [25.13, 42.52], [25.13, 42.51],
        ]]])
        var answer = NationalAnswer(asked: true)
        answer.add(CadastreLookup(parcels: [national("00000.2.5"), national("00000.2.6"),
                                            CadastreParcel(upi: "00000.2.5", geometry: east)]))
        XCTAssertEqual(answer.parcels.map(\.upi), ["00000.2.5", "00000.2.6"])
        XCTAssertEqual(answer.parcels.first?.ekatte, "00000", "the first piece's settlement")
        let found = outcome(["00000.2.5", "00000.2.6"], [], national: answer)
        XCTAssertEqual(found.results.map(\.id), ["upi:00000.2.5", "upi:00000.2.6"])
        let whole = try XCTUnwrap(found.results.first)
        XCTAssertEqual(whole.geometry?.coordinates.count, 2, "both pieces")
        XCTAssertEqual(whole.found?.geometry.foundPolygons(farms: false).count, 2, "both drawn")
        XCTAssertEqual(try XCTUnwrap(whole.region).center.longitude, 25.125, accuracy: 1e-9, "framed whole")
        XCTAssertEqual(found.results.last?.geometry?.coordinates.count, 1, "positive control: one piece, one polygon")
    }

    /// The farm's answer is shown while the cadastre is asked: its numbers
    /// wait, neither unchecked nor not found, and no «Няма намерени» yet.
    func testWhileTheCadastreIsAskedItsNumbersWait() {
        let found = outcome(["00000.2.5", "00000.2.6"], [], national: .asking)
        XCTAssertEqual(found.checking, ["00000.2.5", "00000.2.6"])
        XCTAssertTrue(found.isChecking)
        XCTAssertEqual(found.notFound + found.unchecked + found.notInFarm, [])
        XCTAssertNil(found.problem)
        XCTAssertNil(CadastreSearchWords.summary(found), "«Няма намерени» would be said too soon")
        XCTAssertEqual(CadastreSearchWords.notes(found), [])
        XCTAssertEqual(CadastreSearchWords.checking(found.checking), "Търсят се в кадастъра: 00000.2.5, 00000.2.6.")
        XCTAssertEqual(CadastreSearchWords.checking(["00000.2.5"]), "Търси се в кадастъра: 00000.2.5.")
        // Positive control: answered, nothing found is said.
        XCTAssertEqual(CadastreSearchWords.summary(outcome(["00000.2.5"], [], national: .notAsked)),
                       "Няма намерени парцели.")
    }

    /// THE RULE THAT MATTERS MOST: a cadastre that did not answer, or is not
    /// there, never makes a number «не е намерен».
    func testAnUnansweredCadastreIsNeverNotFound() {
        // An unconfigured cadastre's list is never taken. (An UNAVAILABLE one's
        // is, since agri-saas #3310 made it per settlement — see
        // `testUnavailableIsPerSettlement`.)
        for lookup in [CadastreLookup(configured: false, notFound: ["00000.2.5"])] {
            var answer = NationalAnswer(asked: true)
            answer.add(lookup)
            let found = outcome(["00000.2.5"], [], national: answer)
            XCTAssertEqual(found.notFound, [], "\(lookup)")
            XCTAssertEqual(found.unchecked, ["00000.2.5"])
            XCTAssertEqual(found.problem, lookup.configured ? .unavailable : .notOffered)
        }
        // A number an unavailable answer names nowhere is unchecked.
        var failed = NationalAnswer(asked: true)
        failed.add(CadastreLookup(unavailable: true))
        XCTAssertEqual(outcome(["00000.2.5"], [], national: failed).unchecked, ["00000.2.5"])
        XCTAssertEqual(outcome(["00000.2.5"], [], national: failed).problem, .unavailable)
        // A number the answer names nowhere is unchecked too.
        var silent = NationalAnswer(asked: true)
        silent.add(CadastreLookup())
        XCTAssertEqual(outcome(["00000.2.5"], [], national: silent).unchecked, ["00000.2.5"])
        // Positive control: an answering cadastre's word is taken.
        var answered = NationalAnswer(asked: true)
        answered.add(CadastreLookup(notFound: ["00000.2.5"]))
        XCTAssertEqual(outcome(["00000.2.5"], [], national: answered).notFound, ["00000.2.5"])
    }

    func testAMechanisatorsNumbersAreNotOnTheFarm() {
        let found = outcome(["00000.2.5"], [], national: .notAsked)
        XCTAssertEqual(found.notInFarm, ["00000.2.5"])
        XCTAssertEqual(found.notFound + found.unchecked, [])
    }

    /// «Невалиден номер» and the format only for a number typed wrong. A
    /// field's number, a plain number or a name the farm does not have is
    /// not on the farm — the field's prompt asks for those. A filler word
    /// that found nothing is passed over, and one that names a parcel finds it.
    func testInvalidNumbersWordsAndFillerWords() {
        let named = candidate(parcel("p1", name: "SYNTH-1", nickname: "Нивата"))
        let found = outcome(["имот", "1234", "нивата", "0000.1.1", "00000.13", "SYNTH-7"], [named])
        XCTAssertEqual(found.invalid, ["0000.1.1"])
        XCTAssertEqual(found.notInFarm, ["1234", "00000.13", "SYNTH-7"])
        XCTAssertEqual(found.results.map(\.id), ["parcel:p1"])
        XCTAssertEqual(CadastreSearchWords.notes(found), [
            "Невалиден номер: 0000.1.1. " + CadastreSearchWords.format,
            "Не са намерени в стопанството: 1234, 00000.13, SYNTH-7.",
        ])
        XCTAssertEqual(CadastreSearchWords.notes(outcome(["1234"], [named])),
                       ["Не е намерен в стопанството: 1234."])
    }

    /// Found but not drawn: listed, said, and not walked by the button.
    func testAResultWithNoOutlineIsListedNotWalked() {
        let bare = candidate(parcel("p1", name: "SYNTH-3", drawn: false))
        let drawn = candidate(parcel("p2", name: "SYNTH-2"))
        let found = outcome(["SYNTH-3", "SYNTH-2"], [bare, drawn])
        XCTAssertEqual(found.results.count, 2)
        XCTAssertEqual(found.drawable.map(\.id), ["parcel:p2"])
        XCTAssertEqual(found.withoutOutline, ["SYNTH-3"])
        XCTAssertNil(found.results.first?.found)
        XCTAssertTrue(CadastreSearchWords.notes(found).contains("Без очертание на картата: SYNTH-3."))
    }

    func testTheSummaryAndTheNotes() {
        let one = candidate(parcel("p1", name: "SYNTH-1"))
        let two = candidate(parcel("p2", name: "SYNTH-2"))
        XCTAssertEqual(CadastreSearchWords.summary(outcome(["SYNTH-1"], [one])), "Намерен е 1 парцел.")
        XCTAssertEqual(CadastreSearchWords.summary(outcome(["SYNTH-1", "SYNTH-2"], [one, two])),
                       "Намерени са 2 парцела. Бутонът долу вдясно ги показва един по един.")
        XCTAssertEqual(CadastreSearchWords.summary(outcome(["SYNTH-7"], [one])), "Няма намерени парцели.")

        var offline = NationalAnswer(asked: true)
        offline.problem = .offline
        let notes = CadastreSearchWords.notes(outcome(["00000.2.5", "00000.2.6"], [], national: offline,
                                                      incomplete: true))
        XCTAssertEqual(notes, [
            "Няма интернет връзка, а кадастърът се търси само онлайн. Не са проверени: 00000.2.5, 00000.2.6.",
            "Някои блокове не се заредиха, затова търсенето в стопанството може да е непълно.",
        ])
    }

    /// Plain modern Bulgarian (owner, 2026-11-13): Cyrillic, whole sentences,
    /// and no letter that belongs to Russian.
    func testTheWordsAreBulgarian() {
        var said = [CadastreSearchWords.open, CadastreSearchWords.openHint, CadastreSearchWords.close,
                    CadastreSearchWords.closeSpoken, CadastreSearchWords.field, CadastreSearchWords.prompt,
                    CadastreSearchWords.header, CadastreSearchWords.searching, CadastreSearchWords.fromCadastre,
                    CadastreSearchWords.noOutline, CadastreSearchWords.showOnMap, CadastreSearchWords.format,
                    CadastreSearchWords.checking(["00000.1.4"]), CadastreSearchWords.checking(["00000.1.4", "00000.1.5"])]
        said += [CadastreProblem.offline, .unavailable, .notOffered].map(CadastreSearchWords.reason)
        var all = CadastreOutcome(typed: [], farm: [:], national: .notAsked, farmIncomplete: true)
        all.invalid = ["1"]
        all.notFound = ["00000.1.1"]
        all.notInFarm = ["00000.1.2"]
        all.unchecked = ["00000.1.3"]
        said += CadastreSearchWords.notes(all)
        XCTAssertEqual(CadastreSearchWords.notes(all).count, 5, "positive control: every note was made")
        for text in said {
            XCTAssertNil(text.range(of: "[ыэё]|ь(?!о)", options: .regularExpression), text)
            XCTAssertTrue(text.unicodeScalars.contains { $0.properties.isAlphabetic && $0.value > 0x400 }, text)
        }
        for note in CadastreSearchWords.notes(all) { XCTAssertTrue(note.hasSuffix("."), note) }
    }
}

// MARK: - The national cadastre's answer

final class CadastreLookupTests: XCTestCase {

    private func decode(_ json: String) throws -> CadastreLookup {
        try JSONDecoder().decode(CadastreLookup.self, from: Data(json.utf8))
    }

    func testTheContractReads() throws {
        let answer = try decode("""
        {"configured":true,"unavailable":false,
         "features":[
          {"type":"Feature","properties":{"upi":"00000.2.5","ekatte":"00000","nusetype":"Нива"},
           "geometry":{"type":"Polygon","coordinates":[[[25.1,42.5],[25.2,42.5],[25.2,42.6],[25.1,42.5]]]}},
          {"type":"Feature","properties":{"upi":"00000.2.6","ekatte":null},
           "geometry":{"type":"MultiPolygon","coordinates":[[[[25.1,42.5],[25.2,42.5],[25.2,42.6],[25.1,42.5]]]]}},
          {"type":"Feature","properties":{"upi":"00000.2.7"},"geometry":{"type":"Point","coordinates":[25.1,42.5]}},
          {"type":"Feature","properties":{},"geometry":{"type":"Polygon","coordinates":[]}}
         ],
         "notFound":["00000.9.9"],"invalid":["abc"]}
        """)
        XCTAssertTrue(answer.answered)
        XCTAssertEqual(answer.parcels.map(\.upi), ["00000.2.5", "00000.2.6"], "an odd feature costs only itself")
        XCTAssertEqual(answer.parcels.first?.usage, "Нива")
        XCTAssertNil(answer.parcels.last?.ekatte)
        XCTAssertEqual(answer.parcels.map(\.geometry.type), ["MultiPolygon", "MultiPolygon"])
        XCTAssertTrue(answer.parcels.allSatisfy(\.geometry.hasDrawableRing))
        XCTAssertEqual(answer.notFound, ["00000.9.9"])
        XCTAssertEqual(answer.invalid, ["abc"])
    }

    /// agri-saas #3310: numbers whose settlement is still being read come
    /// back `pending`, with when to ask again.
    func testThePendingContractReads() throws {
        let answer = try decode(#"{"configured":true,"unavailable":false,"features":[],"notFound":[],"invalid":[],"pending":["00000.3.1"],"retryAfterSeconds":5}"#)
        XCTAssertTrue(answer.answered)
        XCTAssertEqual(answer.pending, ["00000.3.1"])
        XCTAssertEqual(answer.retryAfterSeconds, 5)
        let older = try decode("{}")
        XCTAssertEqual(older.pending, [], "a server before #3310 sends neither")
        XCTAssertNil(older.retryAfterSeconds)
    }

    /// A pending number is still being checked: neither found, nor not
    /// found, nor unchecked.
    func testAPendingNumberIsStillChecked() {
        var national = NationalAnswer(asked: true)
        national.add(CadastreLookup(notFound: ["00000.9.9"], pending: ["00000.3.1"], retryAfterSeconds: 5))
        let outcome = CadastreOutcome(typed: ["00000.3.1", "00000.9.9"], farm: [:], national: national,
                                      farmIncomplete: false)
        XCTAssertEqual(outcome.checking, ["00000.3.1"])
        XCTAssertEqual(outcome.notFound, ["00000.9.9"])
        XCTAssertEqual(outcome.unchecked, [])
        XCTAssertNil(outcome.problem)
        XCTAssertTrue(outcome.isChecking)
    }

    /// agri-saas #3310: one settlement read, another failed. The read one's
    /// «not found» stands; the failed one's number is unchecked, never
    /// called not found.
    func testUnavailableIsPerSettlement() {
        var national = NationalAnswer(asked: true)
        national.add(CadastreLookup(unavailable: true, notFound: ["00000.9.9"]))
        let outcome = CadastreOutcome(typed: ["00000.9.9", "11111.1.1"], farm: [:], national: national,
                                      farmIncomplete: false)
        XCTAssertEqual(outcome.notFound, ["00000.9.9"])
        XCTAssertEqual(outcome.unchecked, ["11111.1.1"])
        XCTAssertEqual(outcome.problem, .unavailable)
    }

    /// The server's delay, held to 2…30 seconds, 5 when it gave none.
    func testTheRetryDelayIsHeld() {
        XCTAssertEqual(CadastreSearchStore.serverDelay(nil), .seconds(5))
        XCTAssertEqual(CadastreSearchStore.serverDelay(0), .seconds(2))
        XCTAssertEqual(CadastreSearchStore.serverDelay(7), .seconds(7))
        XCTAssertEqual(CadastreSearchStore.serverDelay(600), .seconds(30))
    }

    func testUnavailableAndUnconfiguredAreNotAnswers() throws {
        XCTAssertFalse(try decode(#"{"configured":true,"unavailable":true,"features":[],"notFound":[],"invalid":[]}"#).answered)
        XCTAssertFalse(try decode(#"{"configured":false,"unavailable":false,"features":[],"notFound":[],"invalid":[]}"#).answered)
        // A flag that does not read is the plain case; what the answer then
        // leaves out is still unchecked, never not found (`CadastreOutcome`).
        let bare = try decode("{}")
        XCTAssertTrue(bare.answered)
        XCTAssertEqual(bare.parcels, [])
    }

    /// The fixture A11yShots draws, through the app's own decoder.
    func testTheFixtureReads() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "cadastre-lookup", withExtension: "json"))
        let answer = try await APIClient.shared.decode(Data(contentsOf: url), as: CadastreLookup.self)
        XCTAssertEqual(answer.parcels.map(\.upi), ["00000.2.5"])
        XCTAssertEqual(answer.notFound, ["00000.9.9"])
    }

    /// One query value, the numbers comma-separated as the server splits
    /// them, each escaped as a query value.
    func testThePathIsTheFarmsAndCarriesTheNumbers() {
        let saved = ActiveFarm.shared.farm
        ActiveFarm.shared.set(Farm(slug: "synthetic-farm", name: nil))
        defer { ActiveFarm.shared.set(saved) }
        XCTAssertEqual(CadastreAPI.lookupPath(ids: ["00000.1.1", "00000.2.2"]),
                       "/api/t/synthetic-farm/cadastre/parcels/lookup?ids=00000.1.1,00000.2.2")
        XCTAssertEqual(CadastreAPI.lookupPath(ids: ["a&b"]), "/api/t/synthetic-farm/cadastre/parcels/lookup?ids=a%26b")
        XCTAssertEqual(CadastreAPI.maxNumbers, 20)
    }

    /// The route's refusals, said in Bulgarian, the limit from the server.
    func testTheRefusalsAreSaidInBulgarian() {
        XCTAssertEqual(UserMessage.httpText(status: 400, code: "CADASTRE_TOO_MANY_IDS", message: nil,
                                            params: ["limit": "20"]),
                       "Твърде много номера наведнъж — до 20.")
        XCTAssertEqual(UserMessage.httpText(status: 400, code: "CADASTRE_TOO_MANY_IDS", message: "Too many"),
                       "Твърде много номера наведнъж.")
        XCTAssertEqual(UserMessage.httpText(status: 400, code: "CADASTRE_IDS_REQUIRED", message: "ids required"),
                       "Въведете поне един кадастрален номер.")
    }

    /// Until agri-saas #3307 is live the route is a 404: that reads as «not
    /// available», never as a server fault and never as not found.
    func testAFailureIsSaidForWhatItIs() {
        XCTAssertEqual(CadastreProblem.from(URLError(.notConnectedToInternet)), .offline)
        XCTAssertEqual(CadastreProblem.from(APIClient.APIError.http(status: 404, code: nil, message: nil)), .notOffered)
        XCTAssertEqual(CadastreProblem.from(APIClient.APIError.http(status: 503, code: nil, message: nil)), .unavailable)
        XCTAssertEqual(CadastreProblem.from(URLError(.timedOut)), .failed("Сървърът не отговори навреме."))
    }
}

// MARK: - The store: the farm, every block, then the cadastre

@MainActor
final class CadastreSearchStoreTests: XCTestCase {

    private static func block(_ id: String, _ name: String) throws -> Location {
        try JSONDecoder().decode(Location.self, from: Data("""
        {"id":"\(id)","name":"\(name)","status":"ACTIVE","boundsJson":null}
        """.utf8))
    }

    /// Records each call to the cadastre, from any thread.
    private actor Calls {
        private(set) var asked: [[String]] = []
        func record(_ ids: [String]) { asked.append(ids) }
    }

    private func index(_ blocks: [Location], _ parcels: [String: [Parcel]]) -> FarmParcelIndex {
        FarmParcelIndex(
            loadBlocks: { publish in publish(.loaded(blocks, .fresh)) },
            loadParcels: { id, publish in
                if let rows = parcels[id] {
                    publish(.loaded(ParcelsResponse(locationId: id, bounds: nil, parcels: rows), .fresh))
                } else {
                    publish(.failed("Няма интернет връзка."))
                }
            })
    }

    /// Waits, a few milliseconds at a time, until `condition` holds: what a
    /// search is held at, before the test lets it go.
    private func waitUntil(_ what: String, _ condition: @MainActor () async -> Bool) async {
        for _ in 0..<1_000 {
            if await condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
        XCTFail("timed out waiting for \(what)")
    }

    /// Every block is searched, not only the open one; then the cadastre,
    /// for the full number the farm does not have.
    func testEveryBlockThenTheCadastre() async throws {
        let open = try Self.block("loc_a", "Блок А")
        let other = try Self.block("loc_b", "Блок Б")
        let calls = Calls()
        let store = CadastreSearchStore(
            index: index([open, other], ["loc_b": [parcel("p2", name: "SYNTH-2", cadastral: "00000.1.2")]]),
            lookup: { ids in
                await calls.record(ids)
                return CadastreLookup(parcels: [national("00000.2.5")])
            })
        await store.search("00000.1.2\n00000.2.5 SYNTH-1", in: open,
                           parcels: [parcel("p1", name: "SYNTH-1")], national: true)
        await store.checkCadastre()
        XCTAssertEqual(store.phase, .done)
        XCTAssertEqual(store.results.map(\.id), ["parcel:p2", "upi:00000.2.5", "parcel:p1"])
        XCTAssertEqual(store.results.first?.place, ["SYNTH-2", "Блок Б"])
        let asked = await calls.asked
        XCTAssertEqual(asked, [["00000.2.5"]], "only the full number the farm does not have")
        XCTAssertTrue(store.isActive)
        XCTAssertFalse(store.isChecking)
        XCTAssertEqual(store.outcome?.farmIncomplete, false)
    }

    /// THE FARM NEVER WAITS FOR THE CADASTRE. Its answer is shown, and
    /// walked by the button, before the cadastre is even asked; the
    /// cadastre's parcels join it in the typed order when it answers.
    func testTheFarmIsShownBeforeTheCadastreAnswers() async throws {
        let open = try Self.block("loc_a", "Блок А")
        let calls = Calls()
        let store = CadastreSearchStore(index: index([open], [:]), lookup: { ids in
            await calls.record(ids)
            return CadastreLookup(parcels: [national("00000.2.5")])
        })
        await store.search("00000.2.5 SYNTH-1", in: open, parcels: [parcel("p1", name: "SYNTH-1")], national: true)
        var asked = await calls.asked
        XCTAssertEqual(asked, [], "the farm's part asks no one")
        XCTAssertEqual(store.phase, .done)
        XCTAssertEqual(store.results.map(\.id), ["parcel:p1"])
        XCTAssertTrue(store.isActive, "the button walks the farm's result meanwhile")
        XCTAssertTrue(store.isChecking)
        let shown = try XCTUnwrap(store.outcome)
        XCTAssertEqual(shown.checking, ["00000.2.5"])
        XCTAssertEqual(CadastreSearchWords.summary(shown), "Намерен е 1 парцел.")

        await store.checkCadastre()
        asked = await calls.asked
        XCTAssertEqual(asked, [["00000.2.5"]])
        XCTAssertFalse(store.isChecking)
        XCTAssertEqual(store.results.map(\.id), ["upi:00000.2.5", "parcel:p1"], "in the typed order")
    }

    /// STILL LOADING (agri-saas #3310): a settlement the server has not read
    /// yet answers `pending`; the store asks again for that number only,
    /// and shows the parcel once it comes.
    func testAPendingNumberIsAskedAgainUntilItIsAnswered() async throws {
        let open = try Self.block("loc_a", "Блок А")
        let calls = Calls()
        let store = CadastreSearchStore(
            index: index([open], [:]),
            lookup: { ids in
                await calls.record(ids)
                let round = await calls.asked.count
                return round == 1
                    ? CadastreLookup(parcels: [national("00000.2.5")], pending: ["00000.3.1"], retryAfterSeconds: 5)
                    : CadastreLookup(parcels: [national("00000.3.1")])
            },
            retryDelay: { _ in .zero })
        await store.search("00000.2.5 00000.3.1", in: open, parcels: [], national: true)
        await store.checkCadastre()
        let asked = await calls.asked
        XCTAssertEqual(asked, [["00000.2.5", "00000.3.1"], ["00000.3.1"]], "the second round asks the pending number only")
        XCTAssertEqual(store.results.map(\.id), ["upi:00000.2.5", "upi:00000.3.1"])
        XCTAssertFalse(store.isChecking)
        XCTAssertNil(store.outcome?.problem)
    }

    /// Past the store's budget a number still pending is unchecked, with the
    /// reason, and never «не е намерен».
    func testStillLoadingPastTheBudgetIsUncheckedNotMissing() async throws {
        let open = try Self.block("loc_a", "Блок А")
        let calls = Calls()
        let store = CadastreSearchStore(
            index: index([open], [:]),
            lookup: { ids in
                await calls.record(ids)
                return CadastreLookup(pending: ids, retryAfterSeconds: 5)
            },
            retryDelay: { _ in .milliseconds(10) },
            retryBudget: .milliseconds(30))
        await store.search("00000.3.1", in: open, parcels: [], national: true)
        await store.checkCadastre()
        let asked = await calls.asked
        XCTAssertEqual(asked.count, 4, "the first ask, then three more within the budget")
        let outcome = try XCTUnwrap(store.outcome)
        XCTAssertEqual(outcome.unchecked, ["00000.3.1"])
        XCTAssertEqual(outcome.notFound, [])
        XCTAssertEqual(outcome.checking, [])
        XCTAssertEqual(outcome.problem, .stillLoading)
        XCTAssertTrue(CadastreSearchWords.notes(outcome).joined(separator: " ").contains("още се изтегля"))
    }

    /// With no signal the farm still answers from its cache, and the
    /// cadastre's numbers are unchecked, not missing.
    func testOfflineTheFarmAnswersAndTheCadastreIsUnchecked() async throws {
        let open = try Self.block("loc_a", "Блок А")
        let other = try Self.block("loc_b", "Блок Б")
        let store = CadastreSearchStore(
            index: index([open, other], [:]),
            lookup: { _ in throw URLError(.notConnectedToInternet) })
        await store.search("SYNTH-1 00000.2.5", in: open, parcels: [parcel("p1", name: "SYNTH-1")], national: true)
        await store.checkCadastre()
        let outcome = try XCTUnwrap(store.outcome)
        XCTAssertEqual(outcome.results.map(\.id), ["parcel:p1"])
        XCTAssertEqual(outcome.unchecked, ["00000.2.5"])
        XCTAssertEqual(outcome.checking, [])
        XCTAssertEqual(outcome.notFound, [])
        XCTAssertEqual(outcome.problem, .offline)
        XCTAssertTrue(outcome.farmIncomplete, "«Блок Б» could not be read")
    }

    /// The server refuses the cadastre to a MECHANISATOR, so it is never
    /// asked for one.
    func testAMechanisatorIsNeverSentToTheCadastre() async throws {
        let open = try Self.block("loc_a", "Блок А")
        let calls = Calls()
        let store = CadastreSearchStore(index: index([open], [:]), lookup: { ids in
            await calls.record(ids)
            return CadastreLookup()
        })
        await store.search("00000.2.5", in: open, parcels: [], national: false)
        XCTAssertFalse(store.isChecking)
        await store.checkCadastre()
        let asked = await calls.asked
        XCTAssertEqual(asked, [])
        XCTAssertEqual(store.outcome?.notInFarm, ["00000.2.5"])
        XCTAssertFalse(store.isActive, "nothing to show: the button keeps the parcels")
    }

    /// A whole number that is a part of a field's «Поле №» finds nothing on
    /// the farm, so it is the cadastre that is asked for it.
    func testAWholeNumberInsideAFieldNumberGoesToTheCadastre() async throws {
        let open = try Self.block("loc_a", "Блок А")
        let calls = Calls()
        let store = CadastreSearchStore(index: index([open], [:]), lookup: { ids in
            await calls.record(ids)
            return CadastreLookup(notFound: ids)
        })
        await store.search("00000.8360.72", in: open, parcels: [parcel("p1", name: "00000.8360.729")], national: true)
        XCTAssertEqual(store.results, [], "not the field whose number is longer")
        await store.checkCadastre()
        let asked = await calls.asked
        XCTAssertEqual(asked, [["00000.8360.72"]])
        XCTAssertEqual(store.outcome?.notFound, ["00000.8360.72"])
    }

    /// At most 20 numbers a call, in turns, in the typed order.
    func testMoreThanTwentyNumbersAreAskedInTurns() async throws {
        let open = try Self.block("loc_a", "Блок А")
        let calls = Calls()
        let store = CadastreSearchStore(index: index([open], [:]), lookup: { ids in
            await calls.record(ids)
            return CadastreLookup(notFound: ids)
        })
        let numbers = (1...25).map { "00000.1.\($0)" }
        await store.search(numbers.joined(separator: "\n"), in: open, parcels: [], national: true)
        await store.checkCadastre()
        let asked = await calls.asked
        XCTAssertEqual(asked.map(\.count), [20, 5])
        XCTAssertEqual(asked.flatMap { $0 }, numbers)
        XCTAssertEqual(store.outcome?.notFound.count, 25)
    }

    /// A clear ends a search that is done, and gives the button back to the
    /// parcels; nothing typed is no search at all.
    func testAClearEndsTheSearch() async throws {
        let open = try Self.block("loc_a", "Блок А")
        let store = CadastreSearchStore(index: index([open], [:]), lookup: { _ in CadastreLookup() })
        await store.search("SYNTH-1", in: open, parcels: [parcel("p1", name: "SYNTH-1")], national: true)
        XCTAssertTrue(store.isActive)
        store.clear()
        XCTAssertEqual(store.phase, .idle)
        XCTAssertEqual(store.results, [])
        XCTAssertFalse(store.isActive, "the button walks the parcels again")
        await store.search("  ", in: open, parcels: [], national: true)
        XCTAssertEqual(store.phase, .idle, "nothing typed is no search")
    }

    /// A clear RETIRES a search still waiting for the farm's blocks: when
    /// they come, its answer never lands.
    func testAClearRetiresASearchWaitingForTheFarm() async throws {
        let open = try Self.block("loc_a", "Блок А")
        let gate = Gate()
        let store = CadastreSearchStore(
            index: FarmParcelIndex(
                loadBlocks: { publish in
                    await gate.wait()
                    publish(.loaded([open], .fresh))
                },
                loadParcels: { id, publish in
                    publish(.loaded(ParcelsResponse(locationId: id, bounds: nil, parcels: []), .fresh))
                }),
            lookup: { _ in CadastreLookup() })
        let running = Task {
            await store.search("SYNTH-1", in: open, parcels: [parcel("p1", name: "SYNTH-1")], national: true)
        }
        await waitUntil("the blocks to be asked for") { await gate.isHolding }
        XCTAssertEqual(store.phase, .searching)
        store.clear()
        await gate.open()
        await running.value
        XCTAssertEqual(store.phase, .idle, "the cleared search never lands")
        XCTAssertNil(store.outcome)
    }

    /// A clear RETIRES a search whose cadastre is still answering.
    func testAClearRetiresTheCadastresAnswerStillComing() async throws {
        let open = try Self.block("loc_a", "Блок А")
        let gate = Gate()
        let store = CadastreSearchStore(index: index([open], [:]), lookup: { _ in
            await gate.wait()
            return CadastreLookup(parcels: [national("00000.2.5")])
        })
        await store.search("00000.2.5", in: open, parcels: [], national: true)
        let checking = Task { await store.checkCadastre() }
        await waitUntil("the cadastre to be asked") { await gate.isHolding }
        store.clear()
        await gate.open()
        await checking.value
        XCTAssertEqual(store.phase, .idle)
        XCTAssertNil(store.outcome, "the cleared search's answer never lands")
    }

    /// A NEWER search retires an older one whose cadastre is still
    /// answering: the older answer never lands over the newer one.
    func testANewerSearchKeepsItsAnswerOverAnOlderOnes() async throws {
        let open = try Self.block("loc_a", "Блок А")
        let gate = Gate()
        let store = CadastreSearchStore(index: index([open], [:]), lookup: { _ in
            await gate.wait()
            return CadastreLookup(parcels: [national("00000.2.5")])
        })
        let own = [parcel("p1", name: "SYNTH-1")]
        await store.search("00000.2.5", in: open, parcels: own, national: true)
        let older = Task { await store.checkCadastre() }
        await waitUntil("the cadastre to be asked") { await gate.isHolding }
        await store.search("SYNTH-1", in: open, parcels: own, national: true)
        await gate.open()
        await older.value
        XCTAssertEqual(store.results.map(\.id), ["parcel:p1"], "the newer search's answer stands")
        XCTAssertFalse(store.isChecking)
    }

    /// Leaving the screen cancels the cadastre's part. It then publishes
    /// nothing — no cancellation said as the cadastre's — and its numbers
    /// stay waiting, so the map asks again when it comes back.
    func testALookupCutShortIsAskedAgain() async throws {
        let open = try Self.block("loc_a", "Блок А")
        let gate = Gate()
        let calls = Calls()
        let store = CadastreSearchStore(index: index([open], [:]), lookup: { ids in
            await calls.record(ids)
            await gate.wait()
            return CadastreLookup(parcels: [national("00000.2.5")])
        })
        await store.search("00000.2.5", in: open, parcels: [], national: true)
        let left = Task { await store.checkCadastre() }
        await waitUntil("the cadastre to be asked") { await gate.isHolding }
        left.cancel()
        await gate.open()
        await left.value
        XCTAssertEqual(store.outcome?.checking, ["00000.2.5"], "still waiting: neither unchecked nor found")
        XCTAssertNil(store.outcome?.problem)
        XCTAssertTrue(store.isChecking)

        await store.checkCadastre()
        XCTAssertEqual(store.results.map(\.id), ["upi:00000.2.5"])
        let asked = await calls.asked
        XCTAssertEqual(asked, [["00000.2.5"], ["00000.2.5"]], "asked again on the way back")
    }

    /// THE CACHED COPY IS ENOUGH. A block's network read can take its full
    /// 15 seconds on a weak signal; the search goes on as soon as each
    /// block has answered once, and the network carries on behind it.
    func testTheIndexIsReadyOnTheCachedCopy() async throws {
        let open = try Self.block("loc_a", "Блок А")
        let gate = Gate()
        let index = FarmParcelIndex(
            loadBlocks: { publish in
                publish(.loaded([open], .stale(since: .distantPast)))
                await gate.wait()
                publish(.loaded([open], .fresh))
            },
            loadParcels: { id, publish in
                publish(.loaded(ParcelsResponse(locationId: id, bounds: nil, parcels: [parcel("p1", name: "SYNTH-1")]),
                                .stale(since: .distantPast)))
                await gate.wait()
                publish(.loaded(ParcelsResponse(locationId: id, bounds: nil, parcels: [parcel("p2", name: "SYNTH-2")]),
                                .fresh))
            })
        let ready = expectation(description: "ready on the cached copy")
        Task {
            await index.ready()
            ready.fulfill()
        }
        await fulfillment(of: [ready], timeout: 60)
        XCTAssertEqual(index.parcels["loc_a"]?.map(\.id), ["p1"], "the cached copy, before the network")
        await gate.open()
        // The fresh copy lands behind it, for the next search.
        await index.allRead()
        XCTAssertEqual(index.parcels["loc_a"]?.map(\.id), ["p2"])
    }
}

/// Holds the "network" back until the test lets it go.
private actor Gate {
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    /// Something is held at the gate.
    var isHolding: Bool { !waiting.isEmpty }

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func open() {
        isOpen = true
        waiting.forEach { $0.resume() }
        waiting = []
    }
}

// MARK: - The results on the map, and the target button over them

@MainActor
final class CadastreResultsOnTheMapTests: XCTestCase {

    private let corners = [CLLocationCoordinate2D(latitude: 1, longitude: 1),
                           CLLocationCoordinate2D(latitude: 1, longitude: 2),
                           CLLocationCoordinate2D(latitude: 2, longitude: 2)]

    /// The three places that take every non-ФБ polygon for the block's
    /// parcel go through `isParcel`: a result is never one.
    func testAResultIsNeverTakenForTheBlocksParcel() {
        XCTAssertTrue(SatelliteParcelMap.isParcel(MKPolygon(coordinates: corners, count: corners.count)),
                      "positive control")
        XCTAssertFalse(SatelliteParcelMap.isParcel(FoundPolygon(coordinates: corners, count: corners.count)))
        XCTAssertFalse(SatelliteParcelMap.isParcel(OrthoBlockPolygon(coordinates: corners, count: corners.count)))
        XCTAssertFalse(square.foundPolygons(farms: true).isEmpty)
        XCTAssertTrue(square.foundPolygons(farms: true).allSatisfy { !SatelliteParcelMap.isParcel($0) })
    }

    /// The cadastre's is dashed and the farm's solid, both amber and heavier
    /// than the parcels' own line, and no fill over the index tiles.
    func testTheCadastresOutlineIsDashedAndTheFarmsSolid() throws {
        let coordinator = SatelliteParcelMap.Coordinator()
        func styled(farms: Bool, tiles: Bool = false) throws -> MKPolygonRenderer {
            let found = try XCTUnwrap(square.foundPolygons(farms: farms).first)
            let renderer = MKPolygonRenderer(polygon: found)
            coordinator.hasOverlay = tiles
            coordinator.styleFound(renderer, for: found)
            return renderer
        }
        XCTAssertNil(try styled(farms: true).lineDashPattern)
        XCTAssertNotNil(try styled(farms: false).lineDashPattern)
        let plain = MKPolygon(coordinates: corners, count: corners.count)
        let parcelLine = MKPolygonRenderer(polygon: plain)
        coordinator.style(parcelLine, for: plain)
        XCTAssertGreaterThan(try styled(farms: true).lineWidth, parcelLine.lineWidth)
        var alpha: CGFloat = -1
        try styled(farms: true, tiles: true).fillColor?.getWhite(nil, alpha: &alpha)
        XCTAssertEqual(alpha, 0, "the index tiles are the data")
    }

    /// The target button walks the results in the typed order and says
    /// «резултат N от M»; a result listed twice counts once.
    func testTheButtonWalksTheResultsInTheTypedOrder() {
        let results = ["00000.1.3", "00000.1.1", "00000.1.3", "00000.1.2"].map {
            CadastreResult(source: .national(national($0)), typed: $0)
        }
        XCTAssertEqual(ParcelFocus.next(after: nil, in: results)?.id, "upi:00000.1.3")
        XCTAssertEqual(ParcelFocus.next(after: "upi:00000.1.3", in: results)?.id, "upi:00000.1.1")
        XCTAssertEqual(ParcelFocus.next(after: "upi:00000.1.1", in: results)?.id, "upi:00000.1.2")
        XCTAssertEqual(ParcelFocus.next(after: "upi:00000.1.2", in: results)?.id, "upi:00000.1.3")
        XCTAssertEqual(ParcelFocus.position(of: results[3], in: results, noun: "резултат"), "резултат 3 от 3")
    }
}

// MARK: - One number format (#731)

final class CadastreDashedNumberTests: XCTestCase {

    /// The owner's farm has parcels named «…-…-…» beside parcels named
    /// «….….…». Either form typed finds either form recorded.
    func testDashesAndDotsFindTheSameParcel() {
        let dashed = candidate(parcel("p1", name: "00000-8360-729"))
        let dotted = candidate(parcel("p2", name: "00000.8360.730"))
        let byCadastre = candidate(parcel("p3", name: "Нива", cadastral: "00000-1-1"))
        let farm = [dashed, dotted, byCadastre]
        XCTAssertEqual(CadastreQuery.farmHits(for: "00000.8360.729", in: farm).map(\.parcel.id), ["p1"])
        XCTAssertEqual(CadastreQuery.farmHits(for: "00000-8360-730", in: farm).map(\.parcel.id), ["p2"])
        XCTAssertEqual(CadastreQuery.farmHits(for: "00000.1.1", in: farm).map(\.parcel.id), ["p3"])
        // Positive control: a different number still finds nothing.
        XCTAssertEqual(CadastreQuery.farmHits(for: "00000.8360.731", in: farm), [])
    }

    /// The map prints every number dotted; a nickname and a worded name as
    /// they were written.
    func testTheMapPrintsNumbersDotted() {
        XCTAssertEqual(parcel("p1", name: "00000-8360-729").mapTitle, "00000.8360.729")
        XCTAssertEqual(parcel("p2", name: "00000.8360.729").mapTitle, "00000.8360.729")
        XCTAssertEqual(parcel("p3", name: "00000-8360-729", nickname: "Долната").mapTitle, "Долната")
        XCTAssertEqual(parcel("p4", name: "SYNTH-1").mapTitle, "SYNTH-1")
        // The record keeps its own spelling: only the map's label changes.
        XCTAssertEqual(parcel("p1", name: "00000-8360-729").title, "00000-8360-729")
    }

    /// A farm result's label on the map, dotted as the parcels' are.
    func testAFarmResultIsLabelledDotted() {
        let result = CadastreResult(source: .farm(candidate(parcel("p1", name: "00000-8360-729"))), typed: "x")
        XCTAssertEqual(result.label, "00000.8360.729")
        let recorded = CadastreResult(source: .farm(candidate(parcel("p2", name: "Нива", cadastral: "00000-1-1"))),
                                      typed: "x")
        XCTAssertEqual(recorded.label, "00000.1.1")
    }

    /// The search's prompt fits one line beside «Затвори» (#731).
    func testThePromptIsShort() {
        XCTAssertLessThanOrEqual(CadastreSearchWords.prompt.count, 12)
    }
}

// MARK: - A местност (#806; owner 2026-12-21)

/// A местност typed whole is searched in the settlements of the farm's own
/// fields, after the farm; a word it was meant as is not called missing.
@MainActor
final class CadastreLocalitySearchTests: XCTestCase {

    private actor Asked {
        private(set) var calls: [(String, [String])] = []
        func record(_ phrase: String, _ settlements: [String]) { calls.append((phrase, settlements)) }
    }

    /// The open block's fields reach the search as its argument (the map
    /// has them loaded), as `ParcelMapView` passes them.
    private func store(_ parcels: [Parcel], asked: Asked,
                       answer: CadastreLocalityAnswer) throws -> (CadastreSearchStore, Location, [Parcel]) {
        let open = try JSONDecoder().decode(Location.self, from: Data("""
        {"id":"loc_a","name":"Блок А","status":"ACTIVE","boundsJson":null}
        """.utf8))
        let index = FarmParcelIndex(
            loadBlocks: { publish in publish(.loaded([open], .fresh)) },
            loadParcels: { id, publish in
                publish(.loaded(ParcelsResponse(locationId: id, bounds: nil, parcels: parcels), .fresh))
            })
        let store = CadastreSearchStore(
            index: index,
            lookup: { _ in CadastreLookup() },
            localitySearch: { phrase, settlements in
                await asked.record(phrase, settlements)
                return answer
            })
        return (store, open, parcels)
    }

    func testThePhraseIsTakenWholeAndOnlyWhenItIsWords() {
        XCTAssertEqual(CadastreQuery.localityQuery(in: "Синтетично"), "Синтетично")
        XCTAssertEqual(CadastreQuery.localityQuery(in: "  местност  Синтетично   поле "), "Синтетично поле")
        XCTAssertEqual(CadastreQuery.localityQuery(in: "«Синтетично поле»"), "Синтетично поле")
        XCTAssertNil(CadastreQuery.localityQuery(in: "00000.13"), "a number is a number")
        XCTAssertNil(CadastreQuery.localityQuery(in: "SYNTH-1"), "a field's number is not a местност")
        XCTAssertNil(CadastreQuery.localityQuery(in: "с"), "one letter is not searched")
    }

    func testThePathCarriesThePhraseAndTheSettlements() {
        let path = CadastreAPI.localityPath("Синтетично поле", ekattes: ["00000", "00001"])
        XCTAssertTrue(path.hasSuffix("&ekatte=00000,00001"), path)
        let q = try? XCTUnwrap(path.components(separatedBy: "by-locality?q=").last?.components(separatedBy: "&").first)
        XCTAssertEqual(q?.removingPercentEncoding, "Синтетично поле")
        XCTAssertFalse(q?.contains(" ") ?? true, "the space is escaped")
    }

    func testTheAnswerReadsItsLocalitiesAndItsParcels() throws {
        let answer = try JSONDecoder().decode(CadastreLocalityAnswer.self, from: Data("""
        {"configured":true,"state":"ok","truncated":false,"retryAfterSeconds":null,"invalid":false,
         "localities":["СИНТЕТИЧНО ПОЛЕ"],
         "features":[{"type":"Feature","properties":{"upi":"00000.13.2","ekatte":"00000","nusetype":"2100","locality":"СИНТЕТИЧНО ПОЛЕ"},
           "geometry":{"type":"MultiPolygon","coordinates":[[[[25.11,42.51],[25.12,42.51],[25.12,42.52],[25.11,42.51]]]]}}]}
        """.utf8))
        XCTAssertEqual(answer.localities, ["СИНТЕТИЧНО ПОЛЕ"])
        XCTAssertEqual(answer.answer.parcels.map(\.upi), ["00000.13.2"])
        XCTAssertEqual(answer.answer.state, .ok)
    }

    func testItIsSearchedInTheFarmsSettlementsAndItsParcelsShown() async throws {
        let asked = Asked()
        let (store, open, fields) = try store(
            [parcel("p1", name: "SYNTH-1", cadastral: "00000.1.2"), parcel("p2", name: "SYNTH-2", cadastral: "00000.4.1")],
            asked: asked,
            answer: CadastreLocalityAnswer(answer: CadastrePrefixAnswer(parcels: [national("00000.13.2")]),
                                           localities: ["СИНТЕТИЧНО ПОЛЕ"]))
        await store.search("синтетично поле", in: open, parcels: fields, national: true)
        XCTAssertEqual(store.outcome?.checking, ["синтетично поле"], "said to be searched while it is")
        await store.checkCadastre()
        let calls = await asked.calls
        XCTAssertEqual(calls.map(\.0), ["синтетично поле"])
        XCTAssertEqual(calls.map(\.1), [["00000"]], "each settlement once")
        let outcome = try XCTUnwrap(store.outcome)
        XCTAssertEqual(store.results.map(\.id), ["upi:00000.13.2"])
        XCTAssertEqual(outcome.notInFarm, [], "the words were a местност, not missing field names")
        XCTAssertTrue(CadastreSearchWords.notes(outcome).contains("Местност: СИНТЕТИЧНО ПОЛЕ."))
    }

    func testAPhraseNoMestnostMatchesSaysSo() async throws {
        let asked = Asked()
        let (store, open, fields) = try store([parcel("p1", name: "SYNTH-1", cadastral: "00000.1.2")], asked: asked,
                                      answer: CadastreLocalityAnswer(answer: CadastrePrefixAnswer()))
        await store.search("несъществуваща", in: open, parcels: fields, national: true)
        await store.checkCadastre()
        let outcome = try XCTUnwrap(store.outcome)
        XCTAssertEqual(outcome.localityMissing, "несъществуваща")
        XCTAssertTrue(CadastreSearchWords.notes(outcome).contains("Няма местност „несъществуваща“ в землищата на Вашите полета."))
    }

    func testAFieldsNameStillFindsTheFieldFirst() async throws {
        let asked = Asked()
        let (store, open, fields) = try store([parcel("p1", name: "Нивата", cadastral: "00000.1.2")], asked: asked,
                                      answer: CadastreLocalityAnswer(answer: CadastrePrefixAnswer()))
        await store.search("Нивата", in: open, parcels: fields, national: true)
        await store.checkCadastre()
        XCTAssertEqual(store.results.map(\.id), ["parcel:p1"], "the farm's own field, found by its name")
    }

    func testWithNoSettlementNothingIsAskedAndTheScreenSaysWhy() async throws {
        let asked = Asked()
        let (store, open, fields) = try store([parcel("p1", name: "Нивата при реката")], asked: asked,
                                      answer: CadastreLocalityAnswer(answer: CadastrePrefixAnswer()))
        await store.search("синтетично", in: open, parcels: fields, national: true)
        await store.checkCadastre()
        let calls = await asked.calls
        XCTAssertTrue(calls.isEmpty)
        let outcome = try XCTUnwrap(store.outcome)
        XCTAssertEqual(outcome.localityNoSettlement, "синтетично")
        XCTAssertEqual(CadastreSearchWords.notes(outcome).filter { $0.contains("землището") }.count, 1)
    }

    func testAMechanisatorIsNeverSentToTheCadastre() async throws {
        let asked = Asked()
        let (store, open, fields) = try store([parcel("p1", name: "SYNTH-1", cadastral: "00000.1.2")], asked: asked,
                                      answer: CadastreLocalityAnswer(answer: CadastrePrefixAnswer()))
        await store.search("синтетично", in: open, parcels: fields, national: false)
        await store.checkCadastre()
        let calls = await asked.calls
        XCTAssertTrue(calls.isEmpty)
        XCTAssertNil(store.outcome?.localityNoSettlement)
    }
}

// MARK: - «Имоти тук» (#806; owner 2026-12-21: the visible map area)

@MainActor
final class CadastreAreaSearchTests: XCTestCase {

    private actor Asked {
        private(set) var areas: [CadastreArea] = []
        func record(_ area: CadastreArea) -> Int { areas.append(area); return areas.count }
    }

    func testTheSquareIsTheMapsMiddleAndNeverWiderThanTheServerReads() throws {
        let small = CadastreArea(centre: 42.5, 25.1, latitudeSpan: 0.01, longitudeSpan: 0.02)
        let ring = try XCTUnwrap(small.polygons.first?.first)
        XCTAssertEqual(ring.first, ring.last, "a closed ring")
        XCTAssertEqual(ring.map { $0[0] }.min()!, 25.09, accuracy: 1e-9, "[lon, lat], as GeoJSON")
        XCTAssertEqual(ring.map { $0[1] }.max()!, 42.505, accuracy: 1e-9)

        let wide = CadastreArea(centre: 42.5, 25.1, latitudeSpan: 2, longitudeSpan: 3)
        let points = try XCTUnwrap(wide.polygons.first?.first)
        let lons = points.map { $0[0] }, lats = points.map { $0[1] }
        XCTAssertLessThan(lons.max()! - lons.min()!, 0.05, "wider than agri-saas WITHIN_MAX_SPAN_DEG")
        XCTAssertLessThan(lats.max()! - lats.min()!, 0.05)
        XCTAssertEqual((lons.max()! + lons.min()!) / 2, 25.1, accuracy: 1e-9, "centred on the map")
        XCTAssertTrue(CadastreArea.isCut(latitudeSpan: 2, longitudeSpan: 3))
        XCTAssertFalse(CadastreArea.isCut(latitudeSpan: 0.01, longitudeSpan: 0.02))
    }

    func testTheBodyCarriesTheOutlineAndNoBlock() throws {
        let body = CadastreAPI.WithinBody(area: CadastreArea(centre: 42.5, 25.1, latitudeSpan: 0.01, longitudeSpan: 0.01))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(body)) as? [String: Any])
        XCTAssertNil(json["block"], "no ФБ to hint with: the key is left out")
        let geometry = try XCTUnwrap(json["geometry"] as? [String: Any])
        XCTAssertEqual(geometry["type"] as? String, "MultiPolygon")
    }

    func testItShowsTheCadastresImotiAndAsksAgainWhileTheSettlementLoads() async throws {
        let asked = Asked()
        let store = CadastreSearchStore(
            areaSearch: { area in
                let round = await asked.record(area)
                return round == 1
                    ? CadastrePrefixAnswer(state: .pending, retryAfterSeconds: 2)
                    : CadastrePrefixAnswer(parcels: [national("00000.13.2"), national("00000.13.3")])
            },
            retryDelay: { _ in .milliseconds(1) })
        await store.searchArea(CadastreArea(centre: 42.5, 25.1, latitudeSpan: 0.01, longitudeSpan: 0.01), cut: false)
        let rounds = await asked.areas.count
        XCTAssertEqual(rounds, 2, "asked again once the settlement was read")
        XCTAssertEqual(store.results.map(\.id), ["upi:00000.13.2", "upi:00000.13.3"])
        XCTAssertTrue(store.isActive, "the target button walks them")
        let outcome = try XCTUnwrap(store.outcome)
        XCTAssertEqual(CadastreSearchWords.summary(outcome), "Намерени са 2 парцела. Бутонът долу вдясно ги показва един по един.")
    }

    func testNothingThereAndACutViewAreSaid() async throws {
        let store = CadastreSearchStore(areaSearch: { _ in CadastrePrefixAnswer() })
        await store.searchArea(CadastreArea(centre: 42.5, 25.1, latitudeSpan: 1, longitudeSpan: 1), cut: true)
        let notes = CadastreSearchWords.notes(try XCTUnwrap(store.outcome))
        XCTAssertTrue(notes.contains("Кадастърът няма имоти в тази част от картата."))
        XCTAssertTrue(notes.contains { $0.hasPrefix("Картата показва голяма площ") })
    }

    /// Over a town there is no field to name the settlement by (agri-saas
    /// #3948). It is full of имоти, so «няма имоти» would be false.
    func testAPlaceThatCannotBeNamedIsNeverNothingThere() async throws {
        let store = CadastreSearchStore(areaSearch: { _ in CadastrePrefixAnswer(state: .noSettlement) })
        await store.searchArea(CadastreArea(centre: 42.5, 25.1, latitudeSpan: 0.01, longitudeSpan: 0.01), cut: false)
        let outcome = try XCTUnwrap(store.outcome)
        XCTAssertFalse(outcome.areaEmpty)
        XCTAssertEqual(CadastreSearchWords.notes(outcome),
                       ["Не може да се определи в кое землище е тази част от картата. Преместете картата над ниви."])
    }

    func testAFailureIsNeverNothingThere() async throws {
        let store = CadastreSearchStore(areaSearch: { _ in throw URLError(.notConnectedToInternet) })
        await store.searchArea(CadastreArea(centre: 42.5, 25.1, latitudeSpan: 0.01, longitudeSpan: 0.01), cut: false)
        let outcome = try XCTUnwrap(store.outcome)
        XCTAssertFalse(outcome.areaEmpty)
        XCTAssertNotNil(outcome.areaProblem)
        XCTAssertFalse(CadastreSearchWords.notes(outcome).contains("Кадастърът няма имоти в тази част от картата."))
    }
}
