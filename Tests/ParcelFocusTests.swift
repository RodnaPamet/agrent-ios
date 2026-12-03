import XCTest
@testable import Agrent

final class ParcelFocusTests: XCTestCase {

    private func parcel(_ id: String) throws -> Parcel {
        try JSONDecoder().decode(Parcel.self, from: Data("""
        {"id":"\(id)","name":"\(id)","cropType":null,"areaHa":1,"geometry":null,
         "soilType":null,"cadastralId":null,"ekatte":null,"hasActiveLease":false}
        """.utf8))
    }

    private func parcels(_ ids: [String]) throws -> [Parcel] {
        try ids.map(parcel)
    }

    func testWalksTheListInOrder() throws {
        let list = try parcels(["a", "b", "c"])
        XCTAssertEqual(ParcelFocus.next(after: "a", in: list)?.id, "b")
        XCTAssertEqual(ParcelFocus.next(after: "b", in: list)?.id, "c")
    }

    /// Wraps, like the web's plain modulo. No end stop.
    func testWrapsAtTheEnd() throws {
        let list = try parcels(["a", "b", "c"])
        XCTAssertEqual(ParcelFocus.next(after: "c", in: list)?.id, "a")
    }

    func testNoFocusYetStartsAtTheFirst() throws {
        let list = try parcels(["a", "b"])
        XCTAssertEqual(ParcelFocus.next(after: nil, in: list)?.id, "a")
    }

    /// The parcel we were on has been deleted from the farm between loads.
    /// The button restarts rather than going dead.
    func testAnUnknownIDRestartsRatherThanFailing() throws {
        let list = try parcels(["a", "b"])
        XCTAssertEqual(ParcelFocus.next(after: "gone", in: list)?.id, "a")
    }

    /// Recentring is a real thing to want. It must not refuse.
    func testOneParcelAlwaysReturnsThatParcel() throws {
        let list = try parcels(["only"])
        XCTAssertEqual(ParcelFocus.next(after: nil, in: list)?.id, "only")
        XCTAssertEqual(ParcelFocus.next(after: "only", in: list)?.id, "only")
    }

    func testNoParcelsReturnsNil() throws {
        XCTAssertNil(ParcelFocus.next(after: nil, in: [Parcel]()))
        XCTAssertNil(ParcelFocus.next(after: "a", in: [Parcel]()))
    }

    /// THE REGRESSION THIS TYPE EXISTS FOR. The list is rebuilt after every
    /// recorded operation; an index would survive that and point elsewhere.
    func testFocusSurvivesTheListBeingRebuiltWithAParcelRemoved() throws {
        let before = try parcels(["a", "b", "c"])
        XCTAssertEqual(ParcelFocus.next(after: "a", in: before)?.id, "b")

        // "a" is gone on the next load. An index of 1 would now mean "c".
        let after = try parcels(["b", "c"])
        XCTAssertEqual(ParcelFocus.next(after: "b", in: after)?.id, "c")
    }

    // MARK: - Spoken position

    func testPositionCountsOverTheParcelsBeingCycled() throws {
        let list = try parcels(["a", "b", "c"])
        XCTAssertEqual(ParcelFocus.position(of: list[1], in: list), "парцел 2 от 3")
    }

    func testPositionIsNilForAParcelNotInTheList() throws {
        XCTAssertNil(ParcelFocus.position(of: try parcel("x"), in: try parcels(["a"])))
    }

    /// A REPEAT MUST NOT TRAP THE BUTTON (#711). Found by id, the second «a»
    /// sent the walk back to the first: a, b, a, b, and «c» was never
    /// reached, while «парцел N от M» counted the repeat. Each counts once,
    /// at its first place.
    func testARepeatCountsOnceAndDoesNotTrapTheButton() throws {
        let list = try parcels(["a", "b", "a", "c"])
        XCTAssertEqual(ParcelFocus.next(after: nil, in: list)?.id, "a")
        XCTAssertEqual(ParcelFocus.next(after: "a", in: list)?.id, "b")
        XCTAssertEqual(ParcelFocus.next(after: "b", in: list)?.id, "c")
        XCTAssertEqual(ParcelFocus.next(after: "c", in: list)?.id, "a")
        XCTAssertEqual(ParcelFocus.position(of: list[3], in: list), "парцел 3 от 3")
    }

    /// While a search is on, the same walk says what it steps through.
    func testASearchCountsResults() throws {
        let list = try parcels(["a", "b"])
        XCTAssertEqual(ParcelFocus.position(of: list[1], in: list, noun: "резултат"), "резултат 2 от 2")
    }
}

/// The three-way cycle. Pure, so it needs no view.
final class ParcelMapModeTests: XCTestCase {

    func testCyclesThroughAllThreeAndReturns() {
        XCTAssertEqual(ParcelMapMode.precise.next, .simplified)
        XCTAssertEqual(ParcelMapMode.simplified.next, .orthophoto)
        XCTAssertEqual(ParcelMapMode.orthophoto.next, .precise)
    }

    /// Three presses from anywhere come home. If `allCases` ever grows a
    /// case without the button being reconsidered, this still passes — but
    /// the count assertion below fails, which is the point.
    func testThreePressesReturnToTheStart() {
        for mode in ParcelMapMode.allCases {
            XCTAssertEqual(mode.next.next.next, mode)
        }
        XCTAssertEqual(ParcelMapMode.allCases.count, 3,
                       "a fourth mode needs the button reconsidered, not just this test updated")
    }

    /// The sown/fallow key belongs on exactly the modes that draw it.
    func testOnlyTheCropColouredModesShowTheLegend() {
        XCTAssertFalse(ParcelMapMode.precise.showsSownFallow)
        XCTAssertTrue(ParcelMapMode.simplified.showsSownFallow)
        XCTAssertFalse(ParcelMapMode.orthophoto.showsSownFallow, "the photo shows what is sown")
    }

    /// Every mode is MapKit since «Ортофотокарта» replaced the Canvas
    /// schematic (#458): each has a camera and a target button.
    func testEveryModeIsAMap() {
        for mode in ParcelMapMode.allCases { XCTAssertTrue(mode.isSatellite, mode.rawValue) }
    }

    func testTheThirdIsTheOrthophoto() {
        XCTAssertEqual(ParcelMapMode.orthophoto.label, "Ортофотокарта")
    }

    /// Behind the server's switch (owner, 2026-10-27): off, the button
    /// cycles the first two, and a saved «Ортофотокарта» goes to the first.
    func testTheOrthophotoIsBehindTheSwitch() {
        let off = ParcelMapMode.available(orthophoto: false)
        XCTAssertEqual(off, [.precise, .simplified])
        XCTAssertEqual(ParcelMapMode.simplified.next(in: off), .precise)
        XCTAssertEqual(ParcelMapMode.orthophoto.next(in: off), .precise)
        XCTAssertEqual(ParcelMapMode.available(orthophoto: true), ParcelMapMode.allCases)
        XCTAssertEqual(OrthophotoAPI.flag, "agro.orthophoto")
    }

    /// Stored by raw value, so renaming a case silently changes what a
    /// phone's saved preference means.
    func testRawValuesArePinned() {
        XCTAssertEqual(ParcelMapMode.precise.rawValue, "precise")
        XCTAssertEqual(ParcelMapMode.simplified.rawValue, "simplified")
        // A phone left on «Схема» opens on the default, «Точни очертания».
        XCTAssertEqual(ParcelMapMode.orthophoto.rawValue, "orthophoto")
        XCTAssertNil(ParcelMapMode(rawValue: "schematic"))
    }

    /// Every mode must have a distinct label and glyph, or the button lies
    /// about where it is going.
    func testLabelsAndIconsAreDistinct() {
        XCTAssertEqual(Set(ParcelMapMode.allCases.map(\.label)).count, 3)
        XCTAssertEqual(Set(ParcelMapMode.allCases.map(\.icon)).count, 3)
        XCTAssertEqual(Set(ParcelMapMode.allCases.map(\.hint)).count, 3)
    }
}

/// A command issued before the map view exists must be neither obeyed nor
/// replayed. Obeying it pinned the farm to a fallback region; replaying it
/// showed a second jump on every rebuild.
@MainActor
final class StaleCameraCommandTests: XCTestCase {

    func testACommandFromBeforeTheViewExistedIsNeverApplied() {
        let coordinator = SatelliteParcelMap.Coordinator()
        // makeUIView opened on `region` and seeded this command's tick.
        coordinator.seed(3)
        XCTAssertFalse(coordinator.consume(3), "the stale command must not fire later")
    }

    func testTheNextRealPressStillWorks() {
        let coordinator = SatelliteParcelMap.Coordinator()
        coordinator.seed(3)
        XCTAssertTrue(coordinator.consume(4))
    }
}

/// A crop the price-series table has never heard of still has to read as
/// Bulgarian-app text rather than as a server enum shouting in English.
final class CommodityFallbackTests: XCTestCase {

    func testKnownCropsStillTranslate() {
        XCTAssertEqual(CommodityName.freeText("WHEAT"), "Пшеница")
        XCTAssertEqual(CommodityName.freeText("wheat"), "Пшеница")
    }

    /// Defensive only. No SCREAMING_SNAKE crop has ever existed in this
    /// server's data — the one I thought I saw was my own fixture.
    func testAnUnmappedServerEnumIsTitleCasedNotShouted() {
        XCTAssertEqual(CommodityName.freeText("SUGAR_BEET"), "Sugar Beet")
    }

    /// The five values production actually holds, plus the two catalogue
    /// values no parcel carries yet. `Grass` is the live gap: one parcel,
    /// and the web has the same hole, so the word is a vocabulary decision
    /// rather than a translation this app should invent alone.
    /// The price series keeps its canonical slug. An existing test says
    /// inventing an alias there "is how a fourth vocabulary starts" — so
    /// the parcel catalogue is a SEPARATE table rather than a fourth, and
    /// `canonical` must not have moved.
    func testTheCommodityVocabularyIsUntouched() {
        XCTAssertEqual(CommodityName.canonical("rapeseed"), "Рапица")
        XCTAssertEqual(CommodityName.canonical("canola"), "Canola")
        XCTAssertEqual(CommodityName.table.count, 15)
    }

    func testTheCropsThisServerActuallyHolds() {
        XCTAssertEqual(CommodityName.freeText("Wheat"), "Пшеница")
        XCTAssertEqual(CommodityName.freeText("Barley"), "Ечемик")
        XCTAssertEqual(CommodityName.freeText("Maize"), "Царевица")
        XCTAssertEqual(CommodityName.freeText("Sunflower"), "Слънчоглед")
        XCTAssertEqual(CommodityName.freeText("Canola"), "Рапица")
        XCTAssertEqual(CommodityName.freeText("Peas"), "Грах")
        // Agreed since: the web's catalogue names it «Тревна площ».
        XCTAssertEqual(CommodityName.freeText("Grass"), "Тревна площ")
    }

    /// Somebody's own words are left exactly as they wrote them.
    func testFreeTextIsNotMangled() {
        XCTAssertEqual(CommodityName.freeText("люцерна"), "люцерна")
        XCTAssertEqual(CommodityName.freeText("пшеница дурум"), "пшеница дурум")
        XCTAssertEqual(CommodityName.freeText("Winter barley"), "Winter barley")
    }

    func testEmptyAndNilStayNil() {
        XCTAssertNil(CommodityName.freeText(nil))
        XCTAssertNil(CommodityName.freeText("   "))
    }
}
