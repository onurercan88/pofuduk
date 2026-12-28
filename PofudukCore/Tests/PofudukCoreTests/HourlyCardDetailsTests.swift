import XCTest
@testable import PofudukCore

final class HourlyCardDetailsTests: XCTestCase {
    private func current(wind: Double = 14.6, uv: Double? = 2.4) -> CurrentWeather {
        CurrentWeather(time: Date(timeIntervalSince1970: 0), temperature: 10, feelsLike: 9, condition: .cloudy, humidity: 72,
                       windSpeedKmh: wind, uvIndex: uv)
    }

    func testBothLines() {
        let details = HourlyCardDetails(current: current(), low: -2.6, high: 14.2)
        XCTAssertEqual(details.range.joined(separator: " · "), "En düşük -3° · En yüksek 14°")
        XCTAssertEqual(details.air.joined(separator: " · "), "Nem %72 · Rüzgâr 15 km/sa · UV 2")
        XCTAssertEqual(details.accessibilityLabel, "En düşük eksi 3 derece, en yüksek 14 derece. "
            + "Nem yüzde 72, rüzgâr saatte 15 kilometre, UV indeksi 2.")
    }

    func testWhatTheSourceDoesNotGiveIsLeftOut() {
        let details = HourlyCardDetails(current: current(uv: nil), low: nil, high: 14)
        XCTAssertEqual(details.range, [], "half a range says nothing")
        XCTAssertEqual(details.air, ["Nem %72", "Rüzgâr 15 km/sa"])
        XCTAssertEqual(details.accessibilityLabel, "Nem yüzde 72, rüzgâr saatte 15 kilometre.")
    }
}
