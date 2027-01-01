import Foundation

/// Ajoute au bloc « À l'écoute » d'une ligne un bouton + qui range le morceau dans une playlist de Music.
///
/// Il montre une coche si le morceau est dans la playlist : un appui l'en retire. Une croix signale un échec : un appui réessaie.
enum PlaylistScript {
    /// Champ ajouté à la réponse (voir `PlaylistAdder.State`), absent si aucune playlist n'est choisie.
    static let stateField = "playlistAdd"
    /// Adresses appelées par le bouton.
    static let addPath = "/api/pad/playlist/add"
    static let removePath = "/api/pad/playlist/remove"

    /// À placer après le style du mode Vinyle, dont le bouton de synchronisation reste au bord.
    static let style = """
    .list-add { display: none; position: absolute; right: 0; top: 50%; width: 56px; height: 56px; margin-top: -28px; \
    z-index: 2; cursor: pointer; opacity: .55; }
    .list-add svg { position: absolute; left: 14px; top: 14px; width: 28px; height: 28px; fill: none; \
    stroke: currentColor; stroke-width: 2; stroke-linecap: round; stroke-linejoin: round; }
    .list-add path { display: none; }
    .list-add.ready .add-plus, .list-add.busy .add-wait, .list-add.done .add-check, .list-add.failed .add-cross { display: inline; }
    .list-add.pressed, .list-add.done, .list-add.failed { opacity: 1; }
    .list-add.busy { pointer-events: none; }
    .list-add.busy svg { -webkit-animation: vinyl-turn 1.2s linear infinite; animation: vinyl-turn 1.2s linear infinite; }
    .shape-wide.can-add .list-add { display: block; }
    .shape-wide.can-add .np-text { padding-right: 56px; }
    .shape-wide.can-add.can-sync .list-add { right: 56px; }
    .shape-wide.can-add.can-sync .np-text { padding-right: 112px; }
    """

    /// Passages de `pad.js` à remplacer, chacun présent une seule fois.
    private static let edits = [
        ("      if (!has(\"player\")) setPlaying(np && np.playing);\n",
         "      if (!has(\"player\")) setPlaying(np && np.playing);\n      listAdd(r, np);\n"),
        ("  function pollNowPlayingOf(r, o) {\n", button + "  function pollNowPlayingOf(r, o) {\n"),
    ]

    private static let button = """
      function listAdd(r, np) {
        var box = r.app.parentNode.parentNode, state = np ? np.\(stateField) : undefined;
        if (!r.listAdd) {
          r.listAdd = document.createElement("div");
          r.listAdd.setAttribute("role", "button");
          r.listAdd.setAttribute("aria-label", "Ajouter à la playlist");
          r.listAdd.innerHTML = '<svg viewBox="0 0 24 24"><path class="add-plus" d="M12 5v14M5 12h14"/><path class="add-wait" d="M12 4a8 8 0 1 1-8 8"/>' +
            '<path class="add-check" d="M5 12.5l4.5 4.5L19 7.5"/><path class="add-cross" d="M7 7l10 10M17 7L7 17"/></svg>';
          box.appendChild(r.listAdd);
          bindTap(r.listAdd, function () {
            var path = / done/.test(r.listAdd.className) ? "\(removePath)" : "\(addPath)";
            r.listAdd.className = "list-add busy";
            api("POST", path, function () { setTimeout(pollNowPlaying, 300); });
          });
        }
        box.classList[state ? "add" : "remove"]("can-add");
        if (r.listAdd.className.indexOf("pressed") < 0) {
          r.listAdd.className = "list-add " + (state || "");
          r.listAdd.setAttribute("aria-label", state === "done" ? "Retirer de la playlist" : "Ajouter à la playlist");
        }
        // Suit l'ajout de plus près que la lecture habituelle.
        clearTimeout(r.listWait);
        if (state === "busy") r.listWait = setTimeout(pollNowPlaying, 1000);
      }

    """

    /// Renvoie le script modifié, ou `nil` si dustyPad a changé et que les passages attendus n'y sont plus.
    static func apply(to script: String) -> String? {
        var result = script
        for (old, new) in edits {
            guard result.components(separatedBy: old).count == 2 else { return nil }
            result = result.replacingOccurrences(of: old, with: new)
        }
        return result
    }
}
