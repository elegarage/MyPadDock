import Foundation

/// Adapte la page du pad au mode Vinyle : un disque remplace la position du morceau, un bouton
/// relance l'écoute, et la pochette s'agrandit à la place des boutons de Music.
enum VinylScript {
    /// Nom d'app renvoyé au pad en mode Vinyle, auquel la page reconnaît ce mode.
    static let appName = "Vinyle"
    /// Champ ajouté à la réponse : vrai pendant une écoute, absent si la reconnaissance est désactivée.
    static let syncField = "vinylSync"
    /// Vrai si un morceau est reconnu.
    static let heardField = "vinylHeard"
    /// Durée du morceau en secondes, absente si elle est inconnue.
    static let durationField = "vinylDuration"
    /// Adresse appelée par le bouton de synchronisation.
    static let syncPath = "/api/pad/vinyl/sync"

    /// Inactives aussi : un appui relancerait Music par-dessus le disque.
    static let style = """
    .vinyl-mode .media-key { opacity: .25 !important; pointer-events: none; }
    .vinyl-hidden { display: none !important; }
    .vinyl-mode .t-seek { pointer-events: none; }
    .vinyl-mode .t-seek > * { visibility: hidden; }
    .vinyl-mode .t-nowplaying.shape-wide:not(.playing) .tag:after { content: "À l'écoute"; }
    .vinyl-disc { display: none; }
    .vinyl-mode .t-seek > .vinyl-disc { display: block; visibility: visible; position: absolute; left: 0; top: 0; right: 0; bottom: 0; }
    .vinyl-disc svg { position: absolute; left: 20px; top: 50%; opacity: .35; \
    -webkit-animation: vinyl-turn 1.8s linear infinite paused; animation: vinyl-turn 1.8s linear infinite paused; }
    .vinyl-disc.heard svg { opacity: 1; -webkit-animation-play-state: running; animation-play-state: running; }
    .vinyl-disc .vol-value { position: absolute; top: 50%; width: auto; min-width: 0; height: 32px; line-height: 32px; \
    margin: -16px 0 0; text-align: left; }
    .vinyl-sync { display: none; position: absolute; right: 0; top: 50%; width: 56px; height: 56px; margin-top: -28px; \
    z-index: 2; cursor: pointer; opacity: .55; }
    .vinyl-sync svg { position: absolute; left: 16px; top: 16px; width: 24px; height: 24px; fill: none; \
    stroke: currentColor; stroke-width: 2; stroke-linecap: round; stroke-linejoin: round; }
    .vinyl-sync.pressed { opacity: 1; }
    .shape-wide.can-sync .vinyl-sync { display: block; }
    .shape-wide.can-sync .np-text { padding-right: 56px; }
    .vinyl-sync.busy { pointer-events: none; }
    .vinyl-sync.busy svg { -webkit-animation: vinyl-turn 1.2s linear infinite; animation: vinyl-turn 1.2s linear infinite; }
    @-webkit-keyframes vinyl-turn { to { -webkit-transform: rotate(360deg); } }
    @keyframes vinyl-turn { to { transform: rotate(360deg); } }
    """

    /// Passages de `pad.js` à remplacer, chacun présent une seule fois.
    private static let edits = [
        ("        bindKey(b, el, refs.label);\n",
         "        bindKey(b, el, refs.label);\n        if (b.action && b.action.type === \"media\") el.className += \" media-key\";\n"),
        ("      var np = res.now_playing;\n",
         "      var np = res.now_playing;\n"
            + "      document.body.classList[np && np.app === \"\(appName)\" ? \"add\" : \"remove\"](\"vinyl-mode\");\n"
            + "      vinylSync(r, np);\n      vinylStage(!!np && np.app === \"\(appName)\");\n      vinylDisc(r, np);\n"),
        ("  function pollNowPlayingOf(r, o) {\n", button + "  function pollNowPlayingOf(r, o) {\n"),
    ]

    /// Ajoute le bouton au bloc au premier passage, puis suit l'écoute en cours.
    private static let button = """
      function vinylSync(r, np) {
        var box = r.app.parentNode.parentNode, state = np ? np.\(syncField) : undefined;
        if (!r.vinylSync) {
          r.vinylSync = document.createElement("div");
          r.vinylSync.className = "vinyl-sync";
          r.vinylSync.setAttribute("role", "button");
          r.vinylSync.setAttribute("aria-label", "Synchroniser le disque");
          r.vinylSync.innerHTML = '<svg viewBox="0 0 24 24"><path transform="translate(24 0) scale(-1 1)" d="M20 11A8 8 0 0 0 5.5 7L3 9.5M3 4v5.5h5.5M4 13a8 8 0 0 0 14.5 4l2.5-2.5M21 20v-5.5h-5.5"/></svg>';
          box.appendChild(r.vinylSync);
          bindTap(r.vinylSync, function () {
            r.vinylSync.classList.add("busy");
            api("POST", "\(syncPath)", function () { setTimeout(pollNowPlaying, 300); });
          });
        }
        box.classList[state === undefined ? "remove" : "add"]("can-sync");
        r.vinylSync.classList[state ? "add" : "remove"]("busy");
      }
      // Le rectangle formé par la pochette, le titre, la position et les boutons est partagé autrement : pochette carrée
      // sur toute la hauteur, titre et disque à côté. Une autre disposition reste telle quelle, boutons grisés.
      function vinylStage(on) {
        var cover, title, seek, keys = [], all = [], moved = false;
        tiles.forEach(function (t) {
          if (t.vinylHome) moved = true;
          var k = t.tile;
          if (k.type === "nowplaying" && k.w > 1 && k.h > 1 && !cover) cover = t;
          else if (k.type === "nowplaying" && k.h === 1 && !title) title = t;
          else if (k.type === "seek" && !seek) seek = t;
          else if (/ media-key/.test(t.el.className)) keys.push(t);
          else return;
          all.push(t);
        });
        if (on === moved) return;
        if (!on) {
          tiles.forEach(function (t) {
            if (t.vinylHome) { t.tile = t.vinylHome; t.vinylHome = null; }
            t.el.classList.remove("vinyl-hidden");
          });
          layout();
          return;
        }
        if (!cover || !title || !seek || !keys.length) return;
        var x = 99, y = 99, right = 0, bottom = 0, area = 0;
        all.forEach(function (t) {
          var k = t.tile;
          x = Math.min(x, k.x); y = Math.min(y, k.y);
          right = Math.max(right, k.x + k.w); bottom = Math.max(bottom, k.y + k.h);
          area += k.w * k.h;
        });
        var w = right - x, h = bottom - y;
        if (area !== w * h || w < h + 2 || h < 2) return;
        function place(t, px, py, pw, ph) {
          var copy = {};
          for (var key in t.tile) copy[key] = t.tile[key];
          copy.x = px; copy.y = py; copy.w = pw; copy.h = ph;
          t.vinylHome = t.tile;
          t.tile = copy;
        }
        place(cover, x, y, h, h);
        place(title, x + h, y, w - h, 1);
        place(seek, x + h, y + 1, w - h, h - 1);
        keys.forEach(function (t) { t.el.classList.add("vinyl-hidden"); });
        layout();
      }
      function vinylDisc(r, np) {
        if (!np || np.app !== "\(appName)") return;
        var spots = document.querySelectorAll(".t-seek");
        for (var i = 0; i < spots.length; i++) {
          var box = spots[i].querySelector(".vinyl-disc");
          if (!box) {
            box = document.createElement("div");
            box.className = "vinyl-disc";
            box.innerHTML = '<svg viewBox="0 0 88 88"><defs><clipPath id="vinyl-label"><circle cx="44" cy="44" r="16"/></clipPath></defs>' +
              '<circle cx="44" cy="44" r="43" fill="#161616" stroke="#555"/>' +
              '<g fill="none" stroke="#3a3a3a"><circle cx="44" cy="44" r="37"/><circle cx="44" cy="44" r="32"/><circle cx="44" cy="44" r="27"/><circle cx="44" cy="44" r="22"/></g>' +
              '<path d="M15 24A35 35 0 0 1 28 13M73 64A35 35 0 0 1 60 75M21 29A27 27 0 0 1 30 21M67 59A27 27 0 0 1 58 67" fill="none" stroke="#bbb" stroke-width="2" stroke-linecap="round"/>' +
              '<circle cx="44" cy="44" r="16" fill="#d71921"/>' +
              '<image x="28" y="28" width="32" height="32" clip-path="url(#vinyl-label)"/>' +
              '<circle cx="44" cy="44" r="2.5" fill="#000"/></svg><div class="vol-value"></div>';
            spots[i].appendChild(box);
          }
          var size = Math.round(Math.max(60, Math.min(spots[i].offsetHeight - 24, spots[i].offsetWidth - 130)));
          var disc = box.firstChild.style;
          disc.width = disc.height = size + "px";
          disc.marginTop = -size / 2 + "px";
          box.lastChild.style.left = size + 40 + "px";
          box.className = "vinyl-disc" + (np.\(heardField) ? " heard" : "");
          box.lastChild.textContent = np.\(durationField) ? mmss(np.\(durationField)) : "";
          var image = box.querySelector("image");
          if (box.getAttribute("data-key") !== np.artKey) {
            box.setAttribute("data-key", np.artKey);
            image.setAttributeNS("http://www.w3.org/1999/xlink", "href", np.artKey
              ? "/api/pad/artwork?token=" + encodeURIComponent(TOKEN) + "&k=" + encodeURIComponent(np.artKey) : "");
            image.style.display = np.artKey ? "" : "none";
          }
        }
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
