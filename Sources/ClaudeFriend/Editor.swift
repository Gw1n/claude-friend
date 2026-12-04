import AppKit

enum Editor {
    /// Выводит наверх окно редактора с этим проектом (если папка уже открыта — просто фокусирует окно)
    static func open(cwd: String) {
        guard !cwd.isEmpty else { return }
        let url = URL(fileURLWithPath: cwd)
        if let editor = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Config.editorBundleID) {
            NSWorkspace.shared.open([url], withApplicationAt: editor,
                                    configuration: NSWorkspace.OpenConfiguration(),
                                    completionHandler: nil)
        } else {
            NSWorkspace.shared.open(url)
        }
    }
}
