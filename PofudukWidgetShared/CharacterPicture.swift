import SwiftUI
import PofudukCore

/// Pofuduk as a still picture for the widget, drawn by the same `CharacterFigure` as in the app. A widget cannot move,
/// and in the tinted look only a picture can keep his eyes and mouth visible.
@MainActor
enum CharacterPicture {
    private static var drawn: [String: UIImage] = [:]

    /// The part of his 200×200 design space in the picture: with an umbrella, a hat or a kite there is more above him.
    /// Wide enough for the soft shadow around him (`WidgetRenderTests` checks that nothing is cut off).
    static func window(for theme: WeatherTheme) -> CGRect {
        switch theme {
        case .rainy, .windy, .stormy: return CGRect(x: -18, y: -50, width: 240, height: 258)
        case .sunny, .snowy, .cloudy, .night: return CGRect(x: -18, y: -16, width: 240, height: 224)
        }
    }

    static func image(theme: WeatherTheme, mood: CharacterMood) -> UIImage? {
        let key = "\(theme)-\(mood)"
        if let known = drawn[key] { return known }
        let window = window(for: theme)
        let figure = CharacterFigure(appearance: CharacterAppearance(mood: mood, theme: theme),
                                     time: CharacterFigure.stillTime, showsShadow: false)
            .frame(width: 200, height: 200)
            .offset(x: -window.minX, y: -window.minY)
            .frame(width: window.width, height: window.height, alignment: .topLeading)
        let renderer = ImageRenderer(content: figure)
        renderer.scale = 2
        let image = renderer.uiImage
        drawn[key] = image
        return image
    }

    static func image(for content: WidgetContent) -> UIImage? {
        image(theme: content.theme, mood: content.mood)
    }
}
