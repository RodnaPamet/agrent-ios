import XCTest
@testable import Agrent

/// «Дом»'s weather keeps its place when the person comes back to it (owner,
/// 2026-12-27): the phone's fix is forgotten as the screen goes, and the
/// farm's weather flashed under another name until the next one.
@MainActor
final class WeatherPlaceSteadyTests: XCTestCase {
    private let phone = WeatherPlace.Point(latitude: 43.2, longitude: 24.3, isPhone: true)
    private let further = WeatherPlace.Point(latitude: 43.5, longitude: 24.3, isPhone: true)
    private let farm = WeatherPlace.Point(latitude: 42.9, longitude: 24.1, isPhone: false)

    @MainActor private final class World {
        var now: WeatherPlace.Point?
        var allowed = true
        var asked: [Double] = []
    }

    private struct Source: WeatherSource {
        let asked: @Sendable (Double) async -> Void
        func report(latitude: Double, longitude: Double) async throws -> WeatherReport {
            await asked(latitude)
            return try await FixtureWeatherSource().report(latitude: latitude, longitude: longitude)
        }
    }

    private func store(_ world: World, patience: Duration = .milliseconds(400)) throws -> DashboardStore {
        let name = "weather-steady-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return DashboardStore(
            preferences: DashboardPreferences(defaults: defaults), permitted: { Set(AppSurface.allCases) },
            locate: { _ in world.now }, expectsPhone: { world.allowed }, patience: patience,
            forecasts: { Source { latitude in await MainActor.run { world.asked.append(latitude) } } })
    }

    func testLeavingAndComingBackChangesNothing() async throws {
        let world = World(), store = try store(world)
        world.now = phone
        await store.showWeather()
        XCTAssertEqual(store.hereTitle, DashboardWords.nearYou)

        // The screen goes: the fix is forgotten, and only the farm is left.
        world.now = farm
        await store.placeMayHaveChanged()
        await store.showWeather()
        XCTAssertEqual(store.place, phone)
        XCTAssertEqual(store.hereTitle, DashboardWords.nearYou)

        // The first fix after the return is the same grid square.
        world.now = phone
        await store.placeMayHaveChanged()
        XCTAssertEqual(Set(world.asked), [phone.latitude], "the farm's weather was asked for")

        // Somewhere else by then: that is a real change.
        world.now = further
        await store.placeMayHaveChanged()
        XCTAssertEqual(store.place, further)
    }

    /// Turned off in the phone's settings: the old place is not held on to.
    func testAPositionNoLongerAllowedIsDropped() async throws {
        let world = World(), store = try store(world)
        world.now = phone
        await store.showWeather()
        world.now = farm
        world.allowed = false
        await store.placeMayHaveChanged()
        XCTAssertEqual(store.place, farm)
        XCTAssertEqual(store.hereTitle, DashboardWords.onTheFarm)
    }

    /// Just opened: the farm is not shown for the second before the first fix.
    func testTheFirstFiguresWaitForThePhone() async throws {
        let world = World(), store = try store(world, patience: .seconds(5))
        world.now = farm
        XCTAssertEqual(store.hereTitle, DashboardWords.nearYou, "named after what is coming")
        async let shown: Void = store.showWeather()
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertTrue(world.asked.isEmpty)
        world.now = phone
        await store.placeMayHaveChanged()
        await shown
        XCTAssertEqual(world.asked, [phone.latitude], "asked once, for the phone")
    }

    /// No fix comes (indoors): the farm's, after the wait, and said to be.
    func testWithoutAFixTheFarmIsShown() async throws {
        let world = World(), store = try store(world, patience: .milliseconds(150))
        world.now = farm
        await store.showWeather()
        XCTAssertEqual(store.place, farm)
        XCTAssertEqual(store.hereTitle, DashboardWords.onTheFarm)
        // And the phone's, when it comes at last.
        world.now = phone
        await store.placeMayHaveChanged()
        XCTAssertEqual(store.place, phone)
    }

    /// Never asked for the position, or refused: nothing waits.
    func testWithoutPermissionTheFarmIsShownAtOnce() async throws {
        let world = World(), store = try store(world, patience: .seconds(30))
        world.now = farm
        world.allowed = false
        await store.showWeather()
        XCTAssertEqual(store.place, farm)
    }
}
