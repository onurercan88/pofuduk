import XCTest
import PofudukCore
@testable import Pofuduk

/// The card "Pofuduk'un yeni sürümü var." on the home screen. Its rules are tested in the core (`UpdateNoticeTests`).
@MainActor
final class UpdateCardTests: XCTestCase {
    private final class Store: StoreVersionSource, @unchecked Sendable {
        private(set) var questions = 0
        /// Runs while the store is asked, on the main actor like the test.
        var whileAsked: (@MainActor () -> Void)?
        func newestVersion() async throws -> AppVersion? {
            questions += 1
            await whileAsked?()
            return AppVersion("999.0")
        }
    }

    private let store = Store()
    private let suite = "UpdateCardTests"
    private var hadForecast: Bool?

    private func makeViewModel(demo: MockWeatherData.Scenario? = nil, repository: WeatherRepository = HomeViewModelTests.DemoLikeRepository(),
                               arguments: [String: Bool] = [:], startsFresh: Bool = true) -> HomeViewModel {
        let defaults = UserDefaults(suiteName: suite)!
        if startsFresh { defaults.removePersistentDomain(forName: suite) }
        for (key, value) in arguments { defaults.set(value, forKey: key) }
        let container = DependencyContainer(speech: PreviewSpeechService(),
                                            location: HomeViewModelTests.StubLocationService(.resolved(MockWeatherData.istanbul)),
                                            liveRepository: repository, initialDemoScenario: demo, storeVersions: store)
        return HomeViewModel(container: container, defaults: defaults)
    }

    override func tearDown() async throws { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }

    private func eventually(_ condition: () -> Bool) async {
        for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    func testTheStoreIsAskedOnceTheForecastIsOnScreen() async {
        let vm = makeViewModel()
        XCTAssertFalse(vm.showsUpdate)
        store.whileAsked = { self.hadForecast = vm.snapshot != nil && vm.loadState == .loaded }
        await vm.onAppear()
        await eventually { vm.showsUpdate }
        XCTAssertTrue(vm.showsUpdate)
        XCTAssertEqual(hadForecast, true)
        await vm.refresh()
        await vm.sceneDidBecomeActive()
        XCTAssertEqual(store.questions, 1)
        XCTAssertTrue(makeViewModel(startsFresh: false).showsUpdate, "at once when the app is opened again")
    }

    func testLaterHidesTheCard() async {
        let vm = makeViewModel()
        await vm.onAppear()
        await eventually { vm.showsUpdate }
        vm.update.putOff()
        XCTAssertFalse(vm.showsUpdate)
        await vm.sceneDidBecomeActive()
        await vm.update.refresh()
        XCTAssertFalse(vm.showsUpdate)
        XCTAssertFalse(makeViewModel(startsFresh: false).showsUpdate, "also when the app is opened again")
    }

    func testNothingIsAskedWithoutAForecastOrWithSampleWeather() async {
        let offline = makeViewModel(repository: HomeViewModelTests.FailingRepository())
        await offline.onAppear()
        await offline.sceneDidBecomeActive()
        let demo = makeViewModel(demo: .sunny)
        await demo.onAppear()
        await demo.sceneDidBecomeActive()
        XCTAssertEqual(store.questions, 0)
        XCTAssertFalse(offline.showsUpdate)
        XCTAssertFalse(demo.showsUpdate)
    }

    func testTheSampleCardOfTheCIPictures() async {
        let vm = makeViewModel(demo: .sunny, arguments: ["pofuduk.updateCard": true])
        XCTAssertTrue(vm.showsUpdate)
        vm.update.putOff()
        XCTAssertFalse(vm.showsUpdate)
        XCTAssertEqual(store.questions, 0)
    }

    func testDebugBuildsNeverAskTheRealStore() async {
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let model = DependencyContainer(speech: PreviewSpeechService()).makeUpdateCardModel(defaults: defaults)
        await model.refresh()
        XCTAssertFalse(model.isDue)
        XCTAssertNil(defaults.object(forKey: "pofuduk.update.askedAt"))
    }
}
