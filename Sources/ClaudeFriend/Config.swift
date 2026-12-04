import Foundation

enum Config {
    /// Порт, на который хуки шлют события. Если меняешь — поменяй и в scripts/install_hooks.py
    static let port: UInt16 = 47823

    /// Какой редактор открывать по клику на сессию.
    /// VS Code: com.microsoft.VSCode, Zed: dev.zed.Zed, Cursor: com.todesktop.230313mzl4w4u92
    static var editorBundleID: String {
        UserDefaults.standard.string(forKey: "editorBundleID") ?? "com.microsoft.VSCode"
    }

    /// Через сколько секунд без событий сессия считается мёртвой и убирается
    static let staleAfter: TimeInterval = 3 * 60 * 60
}
