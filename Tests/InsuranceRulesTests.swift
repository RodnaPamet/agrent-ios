import XCTest
@testable import Agrent

/// The insurer's rules as the server sends them, and what the form does with
/// them. The rules themselves are held on the server
/// (`tests/unit/insurance/cover.test.ts`, agri-saas): this holds that the phone
/// follows whatever it is sent, and still asks when it is sent none.
@MainActor
final class InsuranceRulesTests: XCTestCase {

    private func catalogue() async throws -> InsuranceCatalogue {
        try await InsuranceCatalogueAPI.decode(Data("""
        {"engineVersion":1,"currencySymbol":"€",
         "groups":[{"key":"cereals","name":"Зърнени"},{"key":"maize","name":"Царевица"}],
         "always":{"key":"hail","name":"Градушка","text":"Синтетичен текст."},
         "covers":[{"key":"fire","name":"Пожар","text":"T"},{"key":"storm","name":"Буря","text":"T"},
                   {"key":"frost","name":"Измръзване","text":"T"},{"key":"lateFrost","name":"Късна слана","text":"T"},
                   {"key":"drought","name":"Суша","text":"T"}],
         "deductibles":[{"pct":0,"name":"Няма","text":"T"},{"pct":10,"name":"10%","text":"T"}],
         "about":{"title":"За застраховката","source":"S","facts":[{"key":"a","title":"A","text":"T"}],
                  "documents":[{"key":"d","title":"D","url":"https://example.test/d.pdf"}]},
         "stateAid":{"rateBp":7000,"capCentsPerHa":3865,"firstDca":10000,"title":"Помощ","unclear":"U","withFire":"F",
                     "overFirst":"O","facts":[{"key":"amount","title":"A","text":"T"}],
                     "document":{"key":"ordinance","title":"D","url":"https://example.test/o.docx"}},
         "products":[
          {"key":"wheat","kind":"crop","commodity":"wheat","tariffBp":1000,"name":"Пшеница","blurb":"B","group":"cereals","aid":"cereals",
           "seasons":[{"key":"autumn","name":"Есенна","covers":[
              {"key":"fire","includes":[],"lastDay":null},
              {"key":"frost","includes":["lateFrost"],"lastDay":"2026-11-30"},
              {"key":"lateFrost","includes":["frost"],"lastDay":"2026-11-30"}]},
             {"key":"spring","name":"Пролетна","covers":[
              {"key":"fire","includes":[],"lastDay":null},
              {"key":"frost","includes":[],"lastDay":"2027-04-30"}]}]},
          {"key":"maize","kind":"crop","commodity":"maize","tariffBp":1000,"name":"Царевица","blurb":"B","group":"maize",
           "seasons":[{"key":"spring","name":"Пролетна","covers":[
              {"key":"fire","includes":[],"lastDay":null},{"key":"storm","includes":[],"lastDay":"2027-04-30"},
              {"key":"drought","includes":["storm","fire"],"lastDay":"2027-04-15"}]}]},
          {"key":"maizeSilage","kind":"crop","tariffBp":1000,"name":"Царевица за силаж","blurb":"B","group":"maize",
           "seasons":[{"key":"spring","name":"Пролетна","covers":[]}]},
          {"key":"maizeSeed","kind":"crop","tariffBp":1000,"name":"Царевица за семена","blurb":"B","group":"maize","seasons":[]},
          {"key":"fieldBeans","kind":"crop","tariffBp":1000,"name":"Полски фасул","blurb":"B","group":"maize","seasons":[]},
          {"key":"drought","kind":"peril","tariffBp":1000,"name":"Засушаване","blurb":"B"},
          {"key":"hail","kind":"peril","tariffBp":1000,"name":"Градушка","blurb":"B"}]}
        """.utf8))
    }

    func testAnAnswerWithNoRulesStillDecodesAndSaysSo() async throws {
        let old = try await InsuranceCatalogueAPI.decode(Data("""
        {"engineVersion":1,"currencySymbol":"€","products":[
          {"key":"hail","kind":"peril","tariffBp":1000,"name":"Градушка","blurb":"B"}]}
        """.utf8))
        XCTAssertFalse(old.hasRules)
        XCTAssertNil(old.stateAid)
        let new = try await catalogue()
        XCTAssertTrue(new.hasRules)
    }

    /// The same sums as the server's own test (`tests/unit/insurance/state-aid.test.ts`).
    func testTheStateAidIsTheServersToTheCent() async throws {
        let catalogue = try await catalogue()
        let rules = try XCTUnwrap(catalogue.stateAid)
        func aid(_ premium: Int, _ dca: Double) -> InsurancePremium.Aid? {
            InsurancePremium.stateAid(premiumCents: premium, areaDca: dca, rules: rules)
        }
        XCTAssertEqual(aid(30_000, 100)?.cents, 21_000)
        XCTAssertEqual(aid(80_000, 100), InsurancePremium.Aid(byRateCents: 56_000, capCents: 38_650, overFirst: false))
        XCTAssertEqual(aid(80_000, 100)?.cents, 38_650)
        XCTAssertEqual(aid(1_001, 12.345), InsurancePremium.Aid(byRateCents: 700, capCents: 4_771, overFirst: false))
        XCTAssertEqual(aid(2_000_000, 20_000), InsurancePremium.Aid(byRateCents: 700_000, capCents: 3_865_000, overFirst: true))
        let unusable: [(Int, Double)] = [(0, 100), (-1, 100), (100, 0), (100, .nan), (100, .infinity), (.max, 100)]
        for (premium, dca) in unusable {
            XCTAssertNil(aid(premium, dca), "\(premium) \(dca)")
        }
        // Silage is in no group, so nothing is calculated for it.
        XCTAssertEqual(catalogue.product(key: "wheat")?.aid, "cereals")
        let silage = try XCTUnwrap(catalogue.product(key: "maizeSilage"))
        XCTAssertNil(silage.aid)
        XCTAssertFalse(InsuranceStateAidSection.pays(product: silage, withFire: false))
        // Nor for a policy with fire in it.
        let wheat = try XCTUnwrap(catalogue.product(key: "wheat"))
        XCTAssertTrue(InsuranceStateAidSection.pays(product: wheat, withFire: false))
        XCTAssertFalse(InsuranceStateAidSection.pays(product: wheat, withFire: true))
    }

    func testAnOfferTakesThePlaceOfTheEstimate() {
        func premium(_ offer: String) -> Int? { InsuranceStateAidSection.premium(offer: offer, estimate: 500) }
        XCTAssertEqual(premium(""), 500)
        XCTAssertEqual(premium("  "), 500)
        XCTAssertEqual(premium("850,50"), 85_050)
        XCTAssertNil(premium("0"))
        XCTAssertNil(premium("осем"))
    }

    func testARiskBringsWhatGoesOnlyWithIt() async throws {
        let c = try await catalogue()
        let maize = try XCTUnwrap(c.product(key: "maize")?.seasons?.first)
        XCTAssertEqual(maize.toggled("drought", in: []), ["fire", "storm", "drought"])
        XCTAssertEqual(maize.toggled("fire", in: ["fire", "storm", "drought"]), ["storm"])
        XCTAssertEqual(maize.toggled("drought", in: ["fire", "storm", "drought"]), ["fire", "storm"])
        let wheat = try XCTUnwrap(c.product(key: "wheat")?.seasons?.first)
        XCTAssertEqual(wheat.toggled("lateFrost", in: []), ["frost", "lateFrost"])
        XCTAssertEqual(wheat.toggled("frost", in: ["frost", "lateFrost"]), [])
        // Another crop keeps what it has too.
        XCTAssertEqual(maize.withIncluded(["frost", "fire"]), ["fire"])
    }

    func testTheParcelsCropOpensAsItsOwnProduct() async throws {
        let c = try await catalogue()
        XCTAssertEqual(c.crop(for: "wheat")?.key, "wheat")
        XCTAssertEqual(c.crop(for: "Зимна пшеница")?.key, "wheat")
        XCTAssertEqual(c.crop(for: "Царевица за силаж")?.key, "maizeSilage")
        XCTAssertEqual(c.crop(for: "Царевица")?.key, "maize")
        // The use decides, as on the server: only maize for grain has drought.
        XCTAssertEqual(c.crop(for: "Силажна царевица")?.key, "maizeSilage")
        XCTAssertEqual(c.crop(for: "Царевица за семепроизводство")?.key, "maizeSeed")
        XCTAssertNil(c.crop(for: "Сладка царевица"))
        XCTAssertEqual(c.crop(for: "Winter Wheat")?.key, "wheat")
        XCTAssertEqual(c.crop(for: "Фасул")?.key, "fieldBeans")
        XCTAssertNil(c.crop(for: "Зелен фасул"))
        XCTAssertNil(c.crop(for: "Лозя"))
        XCTAssertNil(c.crop(for: nil))
        // A danger is never a crop, whatever the parcel says.
        XCTAssertNil(c.crop(for: "Градушка"))

        let wheat = c.product(key: "wheat")
        XCTAssertEqual(InsuranceCatalogue.season(of: wheat, cropType: "Пролетна пшеница")?.key, "spring")
        XCTAssertEqual(InsuranceCatalogue.season(of: wheat, cropType: "Пшеница")?.key, "autumn")
        XCTAssertEqual(InsuranceCatalogue.season(of: wheat, cropType: "Есенна пшеница")?.key, "autumn")
        XCTAssertNil(InsuranceCatalogue.season(of: c.product(key: "hail"), cropType: nil))
    }

    func testWhatADraftSaidIsWhatTheFormOpensOn() async throws {
        let c = try await catalogue()
        // Written before the crops: the danger was the product.
        let old = c.opening(on: "Царевица", saidProduct: "drought", saidCovers: nil)
        XCTAssertEqual(old.product, "maize")
        XCTAssertEqual(old.covers, ["fire", "storm", "drought"])
        let hail = c.opening(on: "Пшеница", saidProduct: "hail", saidCovers: nil)
        XCTAssertEqual(hail.product, "wheat")
        XCTAssertEqual(hail.covers, [])

        let new = c.opening(on: "Пшеница", saidProduct: "maize", saidCovers: ["storm"])
        XCTAssertEqual(new.product, "maize")
        XCTAssertEqual(new.season, "spring")
        XCTAssertEqual(new.covers, ["storm"])
        // A crop this answer does not have never becomes another crop.
        XCTAssertNil(c.opening(on: "Пшеница", saidProduct: "rye", saidCovers: nil).product)

        let cached = try await InsuranceCatalogueAPI.decode(Data("""
        {"engineVersion":1,"currencySymbol":"€","products":[
          {"key":"wheat","kind":"crop","commodity":"wheat","tariffBp":1000,"name":"Пшеница","blurb":"B"}]}
        """.utf8))
        XCTAssertNil(cached.opening(on: nil, saidProduct: "rye", saidCovers: nil).product)
        XCTAssertEqual(cached.opening(on: nil, saidProduct: nil, saidCovers: nil).product, "wheat")
    }

    /// The form hands the choice over in words when there is no calculation, and
    /// «Риск» once dropped it: the operator got the parcel alone.
    func testEveryCallerPassesOnWhatTheFormHandsOver() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        for path in ["Agrent/FarmRisk/FarmRiskView.swift", "Agrent/Assistant/PreparedMarketForms.swift"] {
            let source = try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
            XCTAssertTrue(source.contains("InsuranceRequestForm("), path)
            XCTAssertTrue(source.contains("quote, shown, question in"), path)
            XCTAssertTrue(source.contains("question: question)"), path)
        }
    }

    /// The space before «г.» is the one `BgDate` keeps from breaking.
    func testTheLastDayIsSaidAndAPastOneToo() {
        XCTAssertEqual(InsuranceRequestForm.deadline("2027-04-30", today: "2026-12-27"), "Срок: 30 април 2027\u{202F}г.")
        XCTAssertEqual(InsuranceRequestForm.deadline("2027-04-30", today: "2027-04-30"), "Срок: 30 април 2027\u{202F}г.")
        XCTAssertEqual(InsuranceRequestForm.deadline("2026-11-30", today: "2026-12-27"),
                       "Срокът за тази реколта мина на 30 ноември 2026\u{202F}г.")
        XCTAssertEqual(InsuranceRequestForm.deadline(nil, today: "2026-12-27"), "Срок: месец преди жътвата.")
        XCTAssertNil(InsuranceRequestForm.deadline("скоро", today: "2026-12-27"))
    }

    /// With no calculation the choice goes in the message: the server takes it
    /// as fields only inside a quote.
    func testTheChoiceInWordsNamesTheCropAndEveryRisk() async throws {
        let c = try await catalogue()
        let wheat = try XCTUnwrap(c.product(key: "wheat"))
        let season = try XCTUnwrap(wheat.seasons?.first)
        XCTAssertEqual(
            InsuranceRequestForm.choice(product: wheat, season: season, covers: ["frost", "lateFrost"],
                                        deductiblePct: 10, in: c),
            "За застраховане: Пшеница. Сеитба: Есенна. Рискове: Градушка; Измръзване; Късна слана. Самоучастие: 10%.")
    }

    func testTheChoiceIsOnTheWireOnlyWhenThereIsOne() throws {
        func quote(_ lead: CreateLead.Quote) throws -> [String: Any] {
            try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(lead)) as? [String: Any])
        }
        var asked = CreateLead.Quote(productKey: "wheat", areaDca: 10, sumInsuredCents: 100_000, instalments: 1, areaScope: nil)
        let before = FarmRiskStore.fingerprint(parcelID: "p1", quote: asked)
        for absent in ["season", "covers", "deductiblePct"] { XCTAssertNil(try quote(asked)[absent]) }

        asked.season = "autumn"
        asked.covers = ["fire"]
        asked.deductiblePct = 0
        let sent = try quote(asked)
        XCTAssertEqual(sent["season"] as? String, "autumn")
        XCTAssertEqual(sent["covers"] as? [String], ["fire"])
        XCTAssertEqual(sent["deductiblePct"] as? Int, 0)
        // Another choice is another ask, not a retry of the first.
        XCTAssertNotEqual(before, FarmRiskStore.fingerprint(parcelID: "p1", quote: asked))
    }
}
