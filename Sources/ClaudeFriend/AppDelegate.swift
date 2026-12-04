import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: SessionStore!
    private var permissions: PermissionCenter!
    private var music: MusicWatcher!
    private var mascot: MascotController!
    private var statusBar: StatusBarController!
    private var server: EventServer?
    private var pruneTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        store = SessionStore()
        permissions = PermissionCenter()
        mascot = MascotController(store: store, permissions: permissions)
        music = MusicWatcher()
        statusBar = StatusBarController(store: store, mascot: mascot, music: music)
        music.onActiveChanged = { [weak self] playing in self?.mascot.musicChanged(playing) }
        music.onBeat = { [weak self] beat in self?.mascot.musicBeat(beat) }

        mascot.onDockChanged = { [weak self] in self?.statusBar.refresh() }
        store.onChange = { [weak self] in
            self?.statusBar.refresh()
            self?.mascot.update()
        }
        store.onFinished = { [weak self] session in
            self?.mascot.celebrate(session)
        }
        store.onReaction = { [weak self] reaction in self?.mascot.react(reaction) }
        permissions.canShow = { MascotController.visible }
        permissions.onChange = { [weak self] in self?.mascot.update() }
        permissions.onDecision = { [weak self] sid in self?.store.markWorking(sid) }

        do {
            let server = try EventServer(port: Config.port) { [weak self] path, event, reply in
                guard let self else { reply(Data()); return }
                if path.hasPrefix("/permission") {
                    self.store.handle(event)
                    self.permissions.receive(event, reply: reply)
                } else {
                    reply(Data())
                    self.permissions.observe(event)
                    self.store.handle(event)
                }
            }
            server.start()
            self.server = server
        } catch {
            NSLog("ClaudeFriend: не удалось поднять сервер на порту \(Config.port): \(error)")
        }

        pruneTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.store.prune()
            self?.statusBar.refresh()   // чтобы «работаю N мин» в меню не застывало
        }
    }
}
