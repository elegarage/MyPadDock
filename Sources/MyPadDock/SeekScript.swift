import Foundation

/// Fait avancer chaque seconde le temps affiché par le bloc « Piste » de dustyPad.
///
/// dustyPad ne lit la position que toutes les 2 secondes et n'affiche rien entre deux lectures.
/// Ce rythme de lecture est conservé : l'iPad compte lui-même les secondes intermédiaires.
enum SeekScript {
    /// Passages de `pad.js` à remplacer, chacun présent une seule fois.
    private static let edits = [
        // Réponse à une lecture.
        ("function (err, d) { if (!err && !st.dragging) show(d); }",
         "function (err, d) { if (!err && !st.dragging) { if (kind === SEEK) seekRead(d, false); else show(d); } }"),
        // Réponse à un déplacement du curseur.
        ("else if (!err && !st.dragging) show(d);",
         "else if (!err && !st.dragging) { if (kind === SEEK) seekRead(d, true); else show(d); }"),
        ("    var timer = setInterval(function () { if (!el.parentNode) clearInterval(timer); else poll(); }, kind.every);",
         "    var timer = setInterval(function () { if (!el.parentNode) clearInterval(timer); else poll(); }, kind.every);\n" + clock),
    ]

    /// `pos` et `at` : point de départ du compte. Il n'est recalé que si une lecture s'en écarte vraiment,
    /// sinon l'arrondi des positions ferait sauter ou répéter une seconde.
    private static let clock = """
        var clk = { pos: 0, at: 0, last: null, read: 0, on: false, shown: -1 };
        function seekNow() { return clk.pos + (clk.on ? (new Date().getTime() - clk.at) / 1000 : 0); }
        function seekShow(d) {
          var pos = Math.min(d.duration, Math.floor(seekNow()));
          if (pos === clk.shown) return;
          clk.shown = pos;
          show({ level: d.duration ? pos / d.duration * 100 : 0, position: pos, duration: d.duration });
        }
        function seekRead(d, moved) {
          var last = clk.last, was = clk.on;
          // la lecture ne dit pas si la musique joue : elle joue si la position a changé
          if (!moved) clk.on = !!last && !!d.duration && d.position !== last.position;
          if (moved || !clk.on || !was || d.duration !== last.duration || Math.abs(d.position - seekNow()) > 1.5) {
            clk.pos = d.position; clk.at = new Date().getTime();
          }
          clk.last = d; clk.read = new Date().getTime(); clk.shown = -1;
          seekShow(d);
        }
        if (kind === SEEK) var ticker = setInterval(function () {
          if (!el.parentNode) { clearInterval(ticker); return; }
          // sans nouvelle du Mac depuis 5 s, le temps s'arrête
          if (!clk.on || st.dragging || st.sending || document.hidden || new Date().getTime() - clk.read > 5000) return;
          seekShow(clk.last);
        }, 250);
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
