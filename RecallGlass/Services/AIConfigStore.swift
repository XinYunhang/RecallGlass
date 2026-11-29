import Foundation
import Security
import Observation

enum AIProviderPreset: String, CaseIterable, Identifiable {
    case deepseek = "DeepSeek"
    case openai = "OpenAI"
    case gemini = "Gemini"
    case siliconflow = "硅基流动"

    var id: String { rawValue }

    var baseURL: String {
        switch self {
        case .deepseek: return "https://api.deepseek.com/v1"
        case .openai: return "https://api.openai.com/v1"
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta/openai"
        case .siliconflow: return "https://api.siliconflow.cn/v1"
        }
    }

    var defaultModel: String {
        switch self {
        case .deepseek: return "deepseek-chat"
        case .openai: return "gpt-4o-mini"
        case .gemini: return "gemini-2.5-flash"
        case .siliconflow: return "Qwen/Qwen2.5-72B-Instruct"
        }
    }
}

@MainActor
@Observable
final class AIConfigStore {
    static let shared = AIConfigStore()

    private enum Keys {
        static let baseURL = "recall.ai.base_url"
        static let modelName = "recall.ai.model_name"
        static let includeImages = "recall.ai.include_images"
        static let keychainService = "com.xinyunhang.recallglass.ai"
        static let keychainAccount = "api_key"
    }

    var baseURL: String {
        didSet { UserDefaults.standard.set(baseURL, forKey: Keys.baseURL) }
    }

    var modelName: String {
        didSet { UserDefaults.standard.set(modelName, forKey: Keys.modelName) }
    }

    var includeImages: Bool {
        didSet { UserDefaults.standard.set(includeImages, forKey: Keys.includeImages) }
    }

    var apiKey: String {
        didSet { Self.saveKeychainKey(apiKey) }
    }

    var isConfigured: Bool {
        !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !modelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private init() {
        let ud = UserDefaults.standard
        self.baseURL = ud.string(forKey: Keys.baseURL) ?? AIProviderPreset.deepseek.baseURL
        self.modelName = ud.string(forKey: Keys.modelName) ?? AIProviderPreset.deepseek.defaultModel
        self.includeImages = ud.bool(forKey: Keys.includeImages)
        self.apiKey = Self.loadKeychainKey() ?? ""
    }

    func applyPreset(_ preset: AIProviderPreset) {
        baseURL = preset.baseURL
        modelName = preset.defaultModel
    }

    private static func saveKeychainKey(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Keys.keychainService,
            kSecAttrAccount as String: Keys.keychainAccount
        ]
        SecItemDelete(query as CFDictionary)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return }

        var attrs = query
        attrs[kSecValueData as String] = data
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(attrs as CFDictionary, nil)
    }

    private static func loadKeychainKey() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Keys.keychainService,
            kSecAttrAccount as String: Keys.keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
