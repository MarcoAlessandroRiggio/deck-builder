import AppKit
import UserNotifications

// Mostra una notifica di sistema con il pulsante «Riprova». Premendolo esegue il comando passato.
//
//   Notifier --title "Titolo" --body "Testo" [--command "FORCE=1 /bin/bash /percorso/reinstall.sh"]
//
// Senza --command la notifica è solo informativa, senza pulsante.
//
// Senza argomenti (macOS lo riapre per consegnare la risposta a una notifica) aspetta qualche secondo
// la risposta e poi esce. Le notifiche si autorizzano la prima volta da Impostazioni di Sistema ▸ Notifiche.

/// Registro in ~/Library/Logs/DeckBuilderPhone/notifier.log, per capire cosa succede quando si preme un pulsante.
func trace(_ text: String) {
    let folder = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Logs/DeckBuilderPhone")
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appending(path: "notifier.log")
    let line = "\(Date().formatted(.iso8601)) \(text)\n"
    if let handle = try? FileHandle(forWritingTo: file) {
        handle.seekToEndOfFile()
        handle.write(Data(line.utf8))
        try? handle.close()
    } else {
        try? Data(line.utf8).write(to: file)
    }
}

final class Delegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    var title = ""
    var body = ""
    var command = ""

    func applicationDidFinishLaunching(_ notification: Notification) {
        trace("avviata (titolo: \(title.isEmpty ? "nessuno" : title))")
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let retry = UNNotificationAction(identifier: "retry", title: "Riprova", options: [])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "retry", actions: [retry], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: "info", actions: [], intentIdentifiers: [], options: []),
        ])

        guard !title.isEmpty else {
            // Riaperto da un'azione: la risposta arriva subito.
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) { NSApp.terminate(nil) }
            return
        }

        center.requestAuthorization(options: [.alert, .sound]) { granted, error in
            trace("autorizzazione: \(granted)")
            guard granted else {
                FileHandle.standardError.write(Data("Notifiche non autorizzate: \(error?.localizedDescription ?? "negate")\n".utf8))
                DispatchQueue.main.async { NSApp.terminate(nil) }
                return
            }
            let content = UNMutableNotificationContent()
            content.title = self.title
            content.body = self.body
            content.sound = .default
            content.categoryIdentifier = self.command.isEmpty ? "info" : "retry"
            content.userInfo = ["command": self.command]
            center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)) { error in
                if let error {
                    FileHandle.standardError.write(Data("Notifica non inviata: \(error.localizedDescription)\n".utf8))
                    DispatchQueue.main.async { NSApp.terminate(nil) }
                }
            }
        }
        // Resta in attesa di una risposta: un'ora se c'è il pulsante, pochi minuti per un semplice avviso.
        DispatchQueue.main.asyncAfter(deadline: .now() + (command.isEmpty ? 300 : 3600)) { NSApp.terminate(nil) }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        trace("risposta: \(response.actionIdentifier)")
        guard response.actionIdentifier == "retry",
            let command = response.notification.request.content.userInfo["command"] as? String, !command.isEmpty
        else {
            completionHandler()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { NSApp.terminate(nil) }
            return
        }
        completionHandler()
        // Il comando gira fuori dal thread principale e si aspetta la fine, così l'esito resta nel registro.
        DispatchQueue.global().async {
            let process = Process()
            process.executableURL = URL(filePath: "/bin/sh")
            process.arguments = ["-c", command]
            // Ambiente pulito: niente variabili ereditate da chi ha lanciato l'app (es. TEST_NOTIFY).
            let env = ProcessInfo.processInfo.environment
            process.environment = [
                "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": env["HOME"] ?? NSHomeDirectory(),
                "USER": env["USER"] ?? NSUserName(), "LANG": env["LANG"] ?? "it_IT.UTF-8",
            ]
            do {
                trace("eseguo: \(command)")
                try process.run()
                process.waitUntilExit()
                trace("finito con codice \(process.terminationStatus)")
            } catch {
                trace("comando non avviato: \(error.localizedDescription)")
            }
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}

let delegate = Delegate()
var arguments = CommandLine.arguments.dropFirst().makeIterator()
while let argument = arguments.next() {
    switch argument {
    case "--title": delegate.title = arguments.next() ?? ""
    case "--body": delegate.body = arguments.next() ?? ""
    case "--command": delegate.command = arguments.next() ?? ""
    default: break
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
