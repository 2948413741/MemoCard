import Foundation
import Observation
import MemoCardCore

@MainActor
@Observable
final class AppPreferences {
    static let shared = AppPreferences()

    private let defaults = UserDefaults.standard

    var aiBaseURL: String {
        didSet { defaults.set(aiBaseURL, forKey: Keys.aiBaseURL) }
    }

    var aiModel: String {
        didSet { defaults.set(aiModel, forKey: Keys.aiModel) }
    }

    var markdownFontSize: Double {
        didSet { defaults.set(markdownFontSize, forKey: Keys.markdownFontSize) }
    }

    var defaultPaperStyleRaw: String {
        didSet { defaults.set(defaultPaperStyleRaw, forKey: Keys.defaultPaperStyle) }
    }

    var defaultStickyColorRaw: String {
        didSet { defaults.set(defaultStickyColorRaw, forKey: Keys.defaultStickyColor) }
    }

    private enum Keys {
        static let aiBaseURL = "memocard.ai.baseURL"
        static let aiModel = "memocard.ai.model"
        static let markdownFontSize = "memocard.markdown.fontSize"
        static let defaultPaperStyle = "memocard.default.paperStyle"
        static let defaultStickyColor = "memocard.default.stickyColor"
    }

    private init() {
        self.aiBaseURL = defaults.string(forKey: Keys.aiBaseURL) ?? "https://api.openai.com/v1"
        self.aiModel = defaults.string(forKey: Keys.aiModel) ?? "gpt-4o-mini"
        let savedFont = defaults.double(forKey: Keys.markdownFontSize)
        self.markdownFontSize = savedFont >= 12 ? savedFont : 16
        self.defaultPaperStyleRaw = defaults.string(forKey: Keys.defaultPaperStyle) ?? PaperStyle.grid.rawValue
        self.defaultStickyColorRaw = defaults.string(forKey: Keys.defaultStickyColor) ?? StickyColor.cream.rawValue
    }

    var defaultPaperStyle: PaperStyle {
        get { PaperStyle(rawValue: defaultPaperStyleRaw) ?? .grid }
        set { defaultPaperStyleRaw = newValue.rawValue }
    }

    var defaultStickyColor: StickyColor {
        get { StickyColor(rawValue: defaultStickyColorRaw) ?? .cream }
        set { defaultStickyColorRaw = newValue.rawValue }
    }

    func currentOpenAIConfig() -> OpenAIConfig {
        OpenAIConfig(
            baseURL: aiBaseURL,
            model: aiModel,
            apiKey: KeychainStore.loadAPIKey()
        )
    }

    var hasConfiguredAI: Bool {
        let cfg = currentOpenAIConfig()
        return cfg.chatCompletionsURL != nil && !cfg.model.isEmpty && !cfg.apiKey.isEmpty
    }
}
