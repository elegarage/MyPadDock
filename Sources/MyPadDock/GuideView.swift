import AppKit
import SwiftUI

/// Fenêtre d'aide : préparer l'iPad, le relier à MyPadDock, réagir après un redémarrage.
enum GuideWindow {
    private static var window: NSWindow?

    static func show(pad: PadController) {
        if window == nil {
            let new = NSWindow(contentViewController: NSHostingController(rootView: GuideView(pad: pad)))
            new.title = "Configurer l'iPad"
            new.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            new.setContentSize(NSSize(width: 580, height: 680))
            new.contentMinSize = NSSize(width: 460, height: 400)
            new.isReleasedWhenClosed = false
            new.center()
            window = new
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

/// Un élément de contenu ; le texte accepte le Markdown en ligne.
private enum GuideItem {
    case text(String)
    case warning(String)
    case link(String, String)
    case command(String)
}

private struct GuideStep {
    let title: String
    let items: [GuideItem]
}

struct GuideView: View {
    @ObservedObject var pad: PadController
    @AppStorage(Prefs.host) private var host = ""

    private var address: String {
        let trimmed = host.trimmingCharacters(in: .whitespaces)
        return PadClient.isValidHost(trimmed) ? trimmed : "ADRESSE_IP"
    }

    private var steps: [GuideStep] {
        [
            GuideStep(title: "Préparer l'iPad", items: [
                .text("Il faut un iPad que l'on peut jailbreaker et consacrer à cet usage. Ce guide a été suivi sur un iPad Air 1 sous iOS 12.5.8 ; pour un autre modèle, vérifie d'abord quel jailbreak lui correspond."),
                .link("Trouver le jailbreak de ton modèle", "https://ios.cfw.guide/get-started/"),
                .text("Sauvegarde ce que tu veux garder, déconnecte iCloud, puis retire le code de verrouillage. Connecte l'iPad au même Wi-Fi que le Mac."),
                .warning("Un jailbreak affaiblit la sécurité de l'iPad et peut obliger à le restaurer. Ne garde aucun compte personnel dessus."),
            ]),
            GuideStep(title: "Installer le jailbreak", items: [
                .text("Sur l'iPad, ouvre jailbreaks.app dans Safari et installe **Amethyst** (iOS 12 et 13). Ignore les offres payantes."),
                .link("jailbreaks.app", "https://jailbreaks.app"),
                .text("Approuve le profil dans Réglages > Général > **Gestion de l'appareil**. Redémarre l'iPad, ouvre Amethyst et touche **Jailbreak**. Si l'iPad redémarre, attends une minute et recommence."),
                .text("Quand un mot de passe est demandé, choisis-en un unique et note-le : c'est celui de l'accès SSH."),
            ]),
            GuideStep(title: "Installer les outils", items: [
                .text("Dans **Sileo**, actualise les sources, puis installe dans cet ordre :"),
                .text("1. **openssh-server** : permet au Mac d'envoyer des ordres\n2. **Sonar** : charge les modules du jailbreak\n3. **Activator** : endort et réveille l'écran"),
                .warning("N'ajoute ni libhooker ni Substitute : ils font double emploi avec Sonar. Si Sileo annonce des suppressions, annule."),
            ]),
            GuideStep(title: "Relier l'iPad au Mac", items: [
                .text("Sur l'iPad, Réglages > Wi-Fi > **(i)** affiche son adresse IP. Dans MyPadDock, ouvre **Réglages… > iPad**, saisis-la ou trouve-la avec la loupe, puis clique sur **Activer**. Réserve-la dans l'interface de ta box pour qu'elle ne change pas."),
                .text("Clique ensuite sur **Configurer…** et tape le mot de passe SSH dans le Terminal. Il ne sera plus demandé."),
                .text("Vérifie enfin que le compte administrateur refuse le mot de passe d'usine, `alpine` :"),
                .command("ssh root@\(address)"),
                .text("S'il est accepté, change-le aussitôt avec la commande `passwd`."),
            ]),
            GuideStep(title: "Régler l'écran", items: [
                .text("Dans Luminosité et affichage, mets **Verrouillage auto** sur **Jamais** : c'est MyPadDock qui gère la veille. Laisse l'Accès guidé désactivé."),
                .text("Ouvre l'app à afficher, par exemple dustyPad depuis l'écran d'accueil. L'iPad y reviendra à chaque réveil."),
                .text("Garde l'iPad branché sur un chargeur fiable, et arrête de l'utiliser si l'écran se décolle ou si le boîtier gonfle."),
            ]),
            GuideStep(title: "Après un redémarrage de l'iPad", items: [
                .text("Le jailbreak se désactive, mais rien n'est à réinstaller : ouvre **Amethyst**, touche **Jailbreak**, puis rouvre ton app."),
                .text("Si Amethyst ne s'ouvre plus, relance le jailbreak depuis Safari, sur l'iPad (iOS 12 seulement) :"),
                .link("jbme.h4ck.kr", "http://jbme.h4ck.kr"),
                .warning("Ne mets pas iOS à jour et n'utilise pas « Effacer contenu et réglages » tant que l'iPad est jailbreaké."),
            ]),
        ]
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                        StepView(number: index + 1, step: step)
                    }
                }
                .padding(24)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            Divider()
            HStack(spacing: 8) {
                Image(systemName: pad.status.symbol).foregroundStyle(pad.status.color)
                Text(pad.status.label)
                Spacer()
                Button("Vérifier la connexion") { pad.refresh() }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
        }
    }
}

private struct StepView: View {
    let number: Int
    let step: GuideStep

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(number)")
                .font(.headline.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 16, alignment: .trailing)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 10) {
                Text(step.title).font(.headline).accessibilityAddTraits(.isHeader)
                ForEach(Array(step.items.enumerated()), id: \.offset) { _, item in
                    ItemView(item: item)
                }
            }
        }
    }
}

private struct ItemView: View {
    let item: GuideItem

    var body: some View {
        switch item {
        case .text(let text):
            markdown(text)
        case .warning(let text):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                markdown(text)
            }
        case .link(let title, let address):
            Link(title, destination: URL(string: address)!)
        case .command(let command):
            CommandView(command: command)
        }
    }

    private func markdown(_ text: String) -> some View {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return Text((try? AttributedString(markdown: text, options: options)) ?? AttributedString(text))
            .textSelection(.enabled)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct CommandView: View {
    let command: String
    @State private var copied = false

    var body: some View {
        HStack {
            Text(command).font(.callout.monospaced()).textSelection(.enabled)
            Spacer()
            Button(copied ? "Copié" : "Copier") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
    }
}
