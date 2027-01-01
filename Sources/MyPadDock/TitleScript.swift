import Foundation

/// Fait défiler le titre du bloc « À l'écoute » quand il est trop long pour tenir sur une ligne.
///
/// Le début reste affiché 5 secondes, puis le titre avance lentement jusqu'à revenir à son début, et recommence.
/// Le mouvement est une animation CSS : l'iPad ne calcule rien entre deux titres.
enum TitleScript {
    static let style = """
    .np-track.long-title { text-overflow: clip; }
    .long-title .title-run { display: inline-block; white-space: nowrap; will-change: transform; }
    .long-title .title-copy { padding-left: 60px; }
    """

    private static let call = (
        "      r.track.textContent = np ? np.track : (res.hint || \"\");\n",
        "      longTitle(r.track, np ? np.track : (res.hint || \"\"));\n")
    private static let anchor = "  function pollNowPlayingOf(r, o) {\n"

    private static let function = """
      // Appelée à chaque lecture (4 s) : l'animation en cours n'est relancée que si le titre ou la place disponible change.
      function longTitle(el, text) {
        var width = el.clientWidth, key = width + "|" + text;
        if (el.titleKey === key) return;
        el.titleKey = key;
        el.classList.remove("long-title");
        el.textContent = text;
        if (!width || el.scrollWidth <= width) return;
        var run = document.createElement("span"), copy = document.createElement("span");
        run.className = "title-run";
        copy.className = "title-copy";
        run.textContent = copy.textContent = text;
        run.appendChild(copy);
        el.textContent = "";
        el.appendChild(run);
        el.classList.add("long-title");
        // La copie prend exactement la place du début : le retour au départ est invisible.
        var shift = copy.offsetWidth, hold = 5, total = hold + shift / 30;
        var name = "title-run-" + (longTitle.count = (longTitle.count || 0) + 1);
        var steps = "0%," + (hold / total * 100).toFixed(2) + "%{T(0,0,0)}100%{T(-" + shift + "px,0,0)}";
        var rules = document.createElement("style");
        rules.textContent = "@-webkit-keyframes " + name + "{" + steps.replace(/T\\(/g, "-webkit-transform:translate3d(") + "}" +
          "@keyframes " + name + "{" + steps.replace(/T\\(/g, "transform:translate3d(") + "}";
        run.appendChild(rules); // disparaît avec le titre
        run.style.webkitAnimation = run.style.animation = name + " " + total.toFixed(2) + "s linear infinite";
      }

    """

    /// Renvoie le script modifié, ou `nil` si dustyPad a changé et que les passages attendus n'y sont plus.
    static func apply(to script: String) -> String? {
        guard [call.0, anchor].allSatisfy({ script.components(separatedBy: $0).count == 2 }) else { return nil }
        return script.replacingOccurrences(of: call.0, with: call.1)
            .replacingOccurrences(of: anchor, with: function + anchor)
    }
}
