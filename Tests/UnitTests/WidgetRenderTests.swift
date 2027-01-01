import XCTest
import SwiftUI
import PofudukCore
@testable import Pofuduk

/// The home screen widget in every look and size. Writes the pictures only when POFUDUK_SAMPLE_DIR is set (CI).
/// The tinted look and StandBy themselves exist only on a phone.
@MainActor
final class WidgetRenderTests: XCTestCase {
    /// Saturday, 14 November 2026 in Istanbul.
    private func date(_ hour: Int, _ minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = MockWeatherData.istanbul.timeZone
        return calendar.date(from: DateComponents(year: 2026, month: 11, day: 14, hour: hour, minute: minute))!
    }

    /// A sample scenario as if Apple Weather had sent it, checked with Open-Meteo.
    private func content(_ scenario: MockWeatherData.Scenario, _ fetched: Date, at moment: Date? = nil,
                         _ change: (inout WeatherSnapshot) -> Void = { _ in }) throws -> WidgetContent {
        var snapshot = MockWeatherData.snapshot(scenario, now: fetched)
        snapshot.source = .appleWeather
        snapshot.crossCheckSource = .openMeteo
        snapshot.place.source = .manual
        change(&snapshot)
        return WidgetContent(try XCTUnwrap(WidgetForecast(snapshot)), at: moment ?? fetched)
    }

    /// One of each theme.
    private func weather() throws -> [WidgetContent] {
        [try content(.sunny, date(11)), try content(.rainyAfternoon, date(14, 10)), try content(.stormy, date(13)),
         try content(.snowy, date(10)), try content(.cloudy, date(10)), try content(.windy, date(11)), try content(.sunny, date(23))]
    }

    /// The longest place name with the longest sentence.
    private func longest(_ district: String = "Mustafakemalpaşa") throws -> WidgetContent {
        let from = date(16)
        return try content(.cloudy, date(10)) { snapshot in
            snapshot.place = Place(name: "Bursa", district: district, province: "Bursa",
                                   coordinate: Coordinate(latitude: 40.04, longitude: 28.41),
                                   timeZoneIdentifier: "Europe/Istanbul", source: .lastKnown)
            for index in snapshot.hourly.indices where snapshot.hourly[index].time >= from {
                snapshot.hourly[index].condition = .thunderstorm
                snapshot.hourly[index].precipitationProbability = 45
            }
        }
    }

    private func states() throws -> [WidgetContent] {
        let now = Date()
        return [try content(.rainyAfternoon, date(11), at: date(14, 20)), try longest(),
                try content(.rainyAfternoon, date(11), at: date(23)), WidgetContent(nil, at: now),
                WidgetContent(WidgetForecast.sample(now: now), at: WidgetForecast.sampleMoment(now: now))]
    }

    func testEveryThemeIsShown() throws {
        XCTAssertEqual(Set(try weather().map(\.theme)), Set(WeatherTheme.allCases))
        XCTAssertEqual(try states().map(\.state), [.forecast, .reading, .asleep, .noData, .reading])
        XCTAssertEqual(try longest().sentence, "16.00 sonrası gök gürültüsü ihtimali %45.")
    }

    func testRenderWeather() throws {
        for scheme in [ColorScheme.light, .dark] {
            try write(WidgetSheet(contents: try weather(), phone: scheme), "weather-\(look(scheme))")
        }
    }

    func testRenderStates() throws {
        for scheme in [ColorScheme.light, .dark] {
            try write(WidgetSheet(contents: try states(), phone: scheme), "states-\(look(scheme))")
        }
    }

    /// The smallest (with Display Zoom) and the largest iPhone.
    func testRenderSizes() throws {
        let contents = [try content(.rainyAfternoon, date(11)), try content(.rainyAfternoon, date(14, 10)), try longest(),
                        try longest("Gaziosmanpaşa"), try content(.stormy, date(13)),
                        try content(.rainyAfternoon, date(11), at: date(14, 20)), try content(.rainyAfternoon, date(11), at: date(23))]
        for size in [CGSize(width: 292, height: 141), CGSize(width: 321, height: 148), CGSize(width: 364, height: 170)] {
            try write(WidgetSheet(contents: contents, phone: .light, medium: size), "height-\(Int(size.height))")
        }
    }

    func testRenderLargeText() throws {
        let contents = try weather() + states()
        try write(WidgetSheet(contents: contents, phone: .light).environment(\.dynamicTypeSize, .accessibility3), "largetext")
    }

    /// StandBy: on the system's black.
    func testRenderWithoutBackground() throws {
        try write(WidgetSheet(contents: try weather() + states(), phone: .light, hasBackground: false), "nobackground")
    }

    /// His umbrella, hat, kite and the shadow around him end inside the picture.
    func testNothingOfHimIsCutOff() throws {
        for theme in WeatherTheme.allCases {
            for mood in [CharacterMood.idle, .happy, .celebrating, .warning, .sleeping] {
                let image = try XCTUnwrap(CharacterPicture.image(theme: theme, mood: mood), "\(theme) \(mood)")
                let alpha = try edgeAlpha(image)
                XCTAssertLessThanOrEqual(alpha.max() ?? 0, 10, "\(theme) \(mood): left, right, top, bottom \(alpha)")
            }
        }
    }

    // MARK: - Helpers

    private func look(_ scheme: ColorScheme) -> String { scheme == .dark ? "dark" : "light" }

    private func write<Content: View>(_ sheet: Content, _ name: String) throws {
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.uiImage)
        if let dir = ProcessInfo.processInfo.environment["POFUDUK_SAMPLE_DIR"], !dir.isEmpty, let png = image.pngData() {
            try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("check-widget-\(name).png"))
        }
    }

    /// The highest alpha on the left, right, top and bottom edge.
    private func edgeAlpha(_ image: UIImage) throws -> [UInt8] {
        let picture = try XCTUnwrap(image.cgImage)
        let width = picture.width, height = picture.height
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        let data = try XCTUnwrap(context.data)
        // A copy, made while the context still owns the memory.
        let pixels = withExtendedLifetime(context) { [UInt8](UnsafeRawBufferPointer(start: data, count: width * height * 4)) }
        func alpha(_ x: Int, _ y: Int) -> UInt8 { pixels[(y * width + x) * 4 + 3] }
        XCTAssertGreaterThan(alpha(width / 2, height / 2), 200, "he is in the picture")
        var edges: [UInt8] = [0, 0, 0, 0]
        for y in 0..<height {
            edges[0] = max(edges[0], alpha(0, y))
            edges[1] = max(edges[1], alpha(width - 1, y))
        }
        for x in 0..<width {
            edges[2] = max(edges[2], alpha(x, 0))
            edges[3] = max(edges[3], alpha(x, height - 1))
        }
        return edges
    }
}

/// Small and medium side by side, one row per content.
private struct WidgetSheet: View {
    let contents: [WidgetContent]
    let phone: ColorScheme
    var medium = CGSize(width: 338, height: 158)
    var hasBackground = true

    var body: some View {
        VStack(spacing: 12) {
            ForEach(contents.indices, id: \.self) { index in
                HStack(spacing: 12) {
                    widget(contents[index], isMedium: false).frame(width: medium.height, height: medium.height)
                    widget(contents[index], isMedium: true).frame(width: medium.width, height: medium.height)
                }
            }
        }
        .padding(16)
        .background(hasBackground ? Color.gray : Color.black)
    }

    private func widget(_ content: WidgetContent, isMedium: Bool) -> some View {
        let scheme = HomeWidgetLook.scheme(for: content.theme, phone: phone, hasBackground: hasBackground)
        return HomeWidgetView(content: content, picture: CharacterPicture.image(for: content), isMedium: isMedium)
            .background {
                if hasBackground { HomeWidgetBackground(theme: content.theme, scheme: scheme) }
            }
            .environment(\.colorScheme, scheme)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
