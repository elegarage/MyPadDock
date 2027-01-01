import Foundation

/// Ajoute au bloc « À l'écoute » d'une ligne un bouton + qui range le morceau dans une playlist de Music.
///
/// Il montre une coche si le morceau est dans la playlist : un appui propose de l'en retirer, après confirmation. Une croix signale un échec : un appui réessaie.
enum PlaylistScript {
    /// Champ ajouté à la réponse (voir `PlaylistAdder.State`), absent si aucune playlist n'est choisie.
    static let stateField = "playlistAdd"
    /// Adresses appelées par le bouton.
    static let addPath = "/api/pad/playlist/add"
    static let removePath = "/api/pad/playlist/remove"
    /// Paramètre du retrait : titre affiché lors de la confirmation.
    static let trackParameter = "track"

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
    .list-ask { display: none; position: absolute; left: 20px; right: 0; top: 50%; height: 56px; margin-top: -28px; \
    line-height: 56px; z-index: 3; font-size: 16px; white-space: nowrap; }
    .list-ask div { position: absolute; top: 0; height: 56px; text-align: center; cursor: pointer; }
    .list-ask .ask-text { left: 0; right: 212px; text-align: left; overflow: hidden; text-overflow: ellipsis; cursor: default; }
    .list-ask .ask-yes { right: 112px; width: 100px; color: #ff453a; }
    .list-ask .ask-no { right: 0; width: 112px; }
    .list-ask .pressed { opacity: .5; }
    .ask-remove .list-ask { display: block; }
    .ask-remove .np-text, .ask-remove .list-add, .ask-remove .vinyl-sync { visibility: hidden; }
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
          var send = function (path) {
            r.listAdd.className = "list-add busy";
            api("POST", path, function () { setTimeout(pollNowPlaying, 300); });
          };
          // « Garder » couvre la place de la coche : un double appui ne retire rien.
          r.listAsk = document.createElement("div");
          r.listAsk.className = "list-ask";
          r.listAsk.innerHTML = '<div class="ask-text">Retirer de la playlist ?</div>' +
            '<div class="ask-yes" role="button">Retirer</div><div class="ask-no" role="button">Garder</div>';
          box.appendChild(r.listAsk);
          r.closeAsk = function () { clearTimeout(r.askWait); box.classList.remove("ask-remove"); };
          bindTap(r.listAsk.childNodes[1], function () {
            r.closeAsk();
            send("\(removePath)?\(trackParameter)=" + encodeURIComponent(r.askTrack));
          });
          bindTap(r.listAsk.childNodes[2], r.closeAsk);
          bindTap(r.listAdd, function () {
            if (!/ done/.test(r.listAdd.className)) { send("\(addPath)"); return; }
            r.askTrack = r.listTrack;
            box.classList.add("ask-remove");
            clearTimeout(r.askWait);
            r.askWait = setTimeout(r.closeAsk, 8000);
          });
        }
        r.listTrack = np ? np.track : "";
        if (state !== "done" || r.listTrack !== r.askTrack) r.closeAsk();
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
