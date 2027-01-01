# MyPadDock

App de barre des menus qui endort et réveille un iPad jailbreaké en même temps que le Mac.
Pensée pour un vieil iPad qui sert de panneau de contrôle, par exemple avec [dustyPad](https://dustypad.com).

| Événement | iPad |
|---|---|
| Le volume suivi monte (dock branché) | Se réveille |
| Le volume suivi disparaît (dock débranché) | Se met en veille |
| Le Mac se met en veille ou s'éteint | Se met en veille |
| Le Mac se réveille, volume présent | Se réveille |
| L'économiseur d'écran démarre (option) | Se met en veille |
| L'économiseur d'écran s'arrête, volume présent | Se réveille, si c'est l'économiseur qui l'a endormi |

Prérequis : macOS 14 ou plus, et un iPad jailbreaké avec OpenSSH et Activator.

## Installer

```bash
xcode-select --install   # une seule fois, si les outils Apple manquent
./build.sh install
```

L'app est copiée dans `/Applications` : ce dépôt peut ensuite être supprimé.

1. Accepter l'accès au réseau local.
2. Cliquer sur l'icône dans la barre des menus, puis sur **Réglages…**. Dans l'onglet **iPad**, saisir son adresse IP,
   ou la trouver avec la loupe, puis cliquer sur **Activer**.
3. Cliquer sur **Configurer…** et taper le mot de passe SSH de l'iPad dans le Terminal.
4. Choisir le volume à suivre dans l'onglet **Veille**, puis activer **Ouvrir au démarrage** dans **Général**.
   L'option **Suivre l'économiseur d'écran** est dans l'onglet **Veille**, désactivée par défaut.

Le guide pas à pas s'ouvre depuis l'onglet **Général**.

Après un formatage du Mac, refaire ces étapes suffit. Il faut aussi réinstaller dustyPad et sa licence.

## Endormir l'iPad depuis un bouton dustyPad

Facultatif : un bouton du pad fait la même chose que **Endormir** dans le panneau.

1. Dans Raccourcis, créer `pad SLEEP` avec une seule action, **Ouvrir les URL**, réglée sur `mypaddock://sleep`.
2. Le lancer une fois pour accepter l'autorisation.
3. Dans dustyPad, ajouter un bouton qui lance ce raccourci.

Le bouton Home rallume l'iPad. Pour le déverrouiller du même geste, voir l'étape 10 de
[Configurer l'iPad de zéro](#configurer-lipad-de-zéro).

## Synchroniser des prises connectées

Facultatif, avec dustyPad Pro : un bouton de l'iPad affiche l'état réel d'une prise de l'app Domicile,
même si elle est changée depuis un iPhone ou avec Siri.

1. Dans Raccourcis, créer pour chaque prise `nom ON` (allumer) et `nom OFF` (éteindre), jamais « basculer ».
2. Créer `home STATUS`, qui produit un texte avec une ligne `nom=1` ou `nom=0` par prise.
3. Lancer chaque raccourci une fois pour accepter les autorisations.
4. Dans dustyPad, régler le bouton sur `nom ON`, activer « Alterner entre deux actions » et choisir `nom OFF`.

La synchronisation est toujours active. Dans Réglages… > Extensions, section **Prises**, deux modes de **mise à jour** :

- **À chaque appui** (par défaut) : avec le bouton **Actualiser** de l'onglet Extensions, et tout seul à chaque appui
  sur le bouton d'une prise, au démarrage de MyPadDock, au réveil de l'iPad et au lancement de dustyPad.
- **Toutes les 10 s** : en plus, en continu, sauf quand l'iPad est en veille. macOS affiche alors l'icône
  de Raccourcis dans la barre des menus à chaque lecture.

Un appui recale tous les boutons de prises, après quelques secondes. En mode **À chaque appui**, une prise changée depuis
un iPhone ou avec Siri n'apparaît donc qu'au prochain appui ou à la prochaine actualisation.

MyPadDock utilise une interface interne
de dustyPad, qu'une mise à jour peut casser : les boutons marchent alors toujours, mais sans correction.

## Affichage custom

Toujours actif : un bloc dustyPad qui ne montre que la pochette du morceau en cours.

1. Dans dustyPad, ajouter un second widget « À l'écoute », d'au moins 2×2.
2. Au premier lancement de MyPadDock, Music ouvert, accepter l'accès à Music.
3. Dans Réglages… > iPad, cliquer sur **Ouvrir sur l'iPad** : la page s'ouvre dans Safari, déjà appairée.
   Le même bouton est dans le panneau de la barre des menus.
   Toucher Partager > Sur l'écran d'accueil. iOS interdit d'ajouter l'icône à distance.
   L'icône a un point cyan et s'appelle « dustyPad eLe ». Garder l'ancienne en secours.

L'adresse de cette icône contient la clé d'accès à dustyPad : ne pas la partager.

Les widgets « À l'écoute » d'une ligne (2×1 et plus) n'affichent alors que le titre et l'artiste,
sous « Lecture en cours » ou « En pause ». Un titre trop long défile après 5 secondes, puis revient à son début.

Le bloc de position du morceau avance chaque seconde au lieu de toutes les 2 secondes, sans interroger davantage le Mac.
Après une pause, il peut dépasser de quelques secondes avant de se recaler.

Le bloc « Système » affiche en plus la batterie des appareils que dustyPad ignore, par exemple un casque Bluetooth,
s'ils sont connectés au Mac et que macOS connaît leur niveau (`pmset -g accps` les liste). Dans dustyPad, activer
les accessoires de ce bloc. La section **Batteries** de l'onglet Extensions permet d'en masquer et de les renommer.

En streaming, Music ne donne souvent aucune pochette : une icône de musique s'affiche à la place.

MyPadDock relaie dustyPad sur le port 7342 et ajoute le style à sa page, sans modifier l'app. La nouvelle icône
ne marche que si MyPadDock est ouvert ; l'ancienne, sur le port 7341, passe directement par dustyPad.

## Exclure des sorties audio

macOS ne permet pas de masquer une sortie, par exemple celle d'un dock. Dans Réglages… > Extensions,
section **Sorties audio**, décocher celles à ne jamais utiliser.

Dans dustyPad, laisser le bouton « Sortie audio » sur **Next output** : il passe d'une sortie autorisée à l'autre.
Une sortie exclue est quittée aussitôt, même choisie par macOS ou à la main dans les réglages Son.
Après un branchement, le son revient sur la sortie d'avant. Une nouvelle sortie est autorisée par défaut.

Ne marche que si MyPadDock est ouvert. La sortie exclue reste visible dans macOS.

## Écouter une platine vinyle

Facultatif, quand le Mac et une platine partagent le même ampli. Le mode Vinyle met Music en pause et envoie le son
du Mac ailleurs : sur un casque Bluetooth s'il est connecté, sinon sur les haut-parleurs du Mac. Tant qu'il est actif,
la sortie de l'ampli est quittée aussitôt, même si elle se reconnecte.

1. Dans Réglages… > Extensions, section **Platine vinyle**, choisir la **Sortie de l'ampli**.
   Si l'ampli est sur une prise connectée, choisir aussi la **Prise de l'ampli** : l'éteindre quitte alors le mode.
2. Dans Raccourcis, créer `vinyl ON` et `vinyl OFF` avec une seule action, **Ouvrir les URL**, réglée sur
   `mypaddock://vinyl/on` et `mypaddock://vinyl/off`. Lancer chacun une fois pour accepter l'autorisation.
3. Dans dustyPad, régler un bouton sur `vinyl ON`, activer « Alterner entre deux actions » et choisir `vinyl OFF`.

En quittant le mode, le son revient sur l'ampli et Music reste en pause. Si l'ampli a été éteint, le son reste où il est.
Le bouton est recalé en même temps que ceux des prises.
Si l'app Shazam est installée, elle s'ouvre avec le mode Vinyle et se ferme avec lui. La reconnaissance du disque, décrite
plus bas, marche aussi sans elle.
L'entrée de l'ampli (LINE ou PHONO) se change toujours à la main.

### Reconnaître le disque

Le bloc « À l'écoute » montre « Platine vinyle » à la place de Music en mode Vinyle.
Un disque remplace la position du morceau : il tourne tant qu'un morceau est reconnu, avec sa durée à côté.
Si la pochette, le titre, la position et les boutons de lecture forment un rectangle sans trou, la pochette et le disque
s'agrandissent à la place des boutons. Sinon, les boutons restent en place, grisés et sans effet.
MyPadDock peut aussi y afficher le titre et la pochette du disque :

1. Dans Raccourcis, créer `vinyl LISTEN` avec une seule action, **Reconnaître la musique**.
   Décocher **Afficher lors de l'exécution** et **Erreur si non reconnu**.
2. Le lancer une fois, disque en route, pour autoriser le micro.
3. Dans Réglages… > Extensions, section **Platine vinyle**, activer **Reconnaître le disque**.

Le premier morceau donne un album probable ; le deuxième le confirme ou le corrige. Une réédition ou une compilation
peut être confondue avec l'original, et un disque rare rester inconnu.

Chaque écoute dure 15 à 25 s. Elle a lieu toutes les 75 s environ, puis surtout vers la fin prévue de
chaque morceau : le titre change donc avec un peu de retard. Les écoutes s'espacent si rien n'est reconnu, et s'arrêtent
quand le pad n'est pas affiché. macOS montre alors le point orange du micro et l'icône de Raccourcis.

Le bouton ⟳ du bloc du titre lance une écoute tout de suite, par exemple après un changement de disque.
Il tourne pendant chaque écoute. **Actualiser**, dans Réglages… > Extensions, fait la même chose.

Il arrive que le service de reconnaissance de macOS, `shazamd`, se bloque et refuse toutes les écoutes ; Raccourcis parle alors
de conditions de réseau. MyPadDock le détecte après deux refus espacés d'environ 30 s, force son redémarrage et réessaie une fois. À la main :
`killall -9 shazamd`.

Le micro du MacBook est coupé quand le capot est fermé. Shazam reçoit une empreinte du son, et le catalogue d'Apple
l'artiste et le titre.

## Ajouter un morceau à une playlist

En mode Vinyle, un bouton **+** à côté du titre range le morceau reconnu dans une playlist de Music.
Une coche montre qu'il y est déjà : un appui propose de l'en retirer, avec **Retirer** ou **Garder**, sans toucher à la bibliothèque. Une croix signale un échec,
détaillé dans le journal : un appui réessaie.

1. Dans Réglages… > Extensions, section **Platine vinyle**, choisir la playlist sous **Ajouter à une playlist**.
   Sans playlist choisie, le bouton n'apparaît pas.
2. Créer dans Raccourcis `vinyl NEXT` et `vinyl PLAY`, qui reçoivent du **texte**. Première action :
   **Rechercher dans l'iTunes Store** l'entrée du raccourci (catégorie Musique, résultats Morceaux, 1 élément). Deuxième,
   avec le résultat : **Ajouter à la file d'attente**, réglée sur **Ensuite**, pour `vinyl NEXT` ; **Lire la musique**
   pour `vinyl PLAY`. Les lancer une fois pour accepter les autorisations.

Un titre déjà dans la bibliothèque est ajouté directement. Sinon, Music n'ajoute que le morceau sélectionné dans son lecteur :
MyPadDock glisse donc le titre après le morceau en pause avec `vinyl NEXT`, l'ajoute, puis glisse de la même
façon le morceau de départ pour y revenir, à la même position. Rien ne reste dans la file d'attente.
Si des titres y attendaient déjà, ou si le morceau en pause n'est pas au catalogue, le titre ajouté y reste : MyPadDock le
saute quand son tour arrive, sauf s'il a été relancé entre-temps. Si Music n'a rien en pause, `vinyl PLAY` lance le titre
quelques secondes, volume à zéro. Rien n'est ajouté si le catalogue propose un autre titre ou un autre artiste.
Un titre en streaming est aussi ajouté à la bibliothèque, car Music l'exige. Un morceau déjà présent n'est pas ajouté deux fois.

## N'avoir qu'une icône dans la barre des menus

L'icône de dustyPad peut être masquée, par exemple avec Bartender : le bouton **Ouvrir dustyPad** de MyPadDock
affiche sa fenêtre. L'icône de MyPadDock s'estompe quand l'iPad est en veille et devient un triangle en cas de problème.

## Suivre les mises à jour de dustyPad

Une mise à jour de dustyPad peut casser les extensions : mieux vaut désactiver sa mise à jour automatique.
MyPadDock cherche chaque jour la dernière version sur GitHub et prévient par une notification, une pastille rouge
sur l'icône de la barre des menus et une ligne dans le panneau.
Il ne télécharge et n'installe rien.

Après une mise à jour, le panneau signale que les extensions n'ont pas été testées. Une fois vérifiées ou adaptées,
changer `testedVersion` dans `DustyPadUpdates.swift` et recompiler.

## Configurer l'iPad de zéro

Testé avec un iPad Air 1, iOS 12.5.8, Amethyst 1.1, Sonar 1.1.2 et Activator 1.9.13.

1. Configurer l'iPad sans code ni compte iCloud, sur le même Wi-Fi que le Mac.
2. Réserver son adresse IP dans l'interface de la box.
3. Dans Safari, sur l'iPad, installer **Amethyst** depuis [jailbreaks.app](https://jailbreaks.app)
   ([guide](https://ios.cfw.guide/installing-amethyst/)). Approuver le profil dans
   Réglages > Général > Gestion de l'appareil. Si le site indique « Revoked », passer par le câble :
   voir [Amethyst ne s'ouvre plus](#amethyst-ne-souvre-plus).
4. Redémarrer, ouvrir Amethyst, toucher **Jailbreak**, et recommencer une fois s'il le demande.
5. Quand il est demandé, choisir un mot de passe SSH unique et le ranger dans le gestionnaire de mots de passe.
6. Dans Sileo, installer dans cet ordre : `openssh-server`, **Sonar**, puis **Activator**.
7. Vérifier que `ssh root@IP` refuse le mot de passe `alpine`. Sinon, le changer avec `passwd`.
8. Dans Safari, ouvrir `http://dustypad.local:7341`, puis Partager > Sur l'écran d'accueil.
   Appairer **depuis cette icône**.
9. Régler Luminosité et affichage > Verrouillage auto sur **Jamais**, et laisser l'Accès guidé désactivé.
10. Facultatif, pour déverrouiller sans glisser : dans Activator, **At Lock Screen** > **Home Button**, associer
    **Single Press** et **Short Hold** à **Dismiss Lock Screen**. Maintenir Home environ une seconde rallume
    et déverrouille alors l'iPad en un seul geste ; sinon, il faut deux appuis.

Ne jamais mettre iOS à jour ni utiliser « Effacer contenu et réglages » sur l'iPad jailbreaké.

## Après un redémarrage de l'iPad

Le jailbreak est désactivé, mais rien n'est à réinstaller : ouvrir **Amethyst**, toucher **Jailbreak**,
puis rouvrir dustyPad.

### Amethyst ne s'ouvre plus

Le message « Impossible de vérifier l'app » signifie en général que le certificat de jailbreaks.app a été révoqué.
Réinstaller depuis ce site ne sert alors à rien, et il est inutile de payer un certificat.

Sans câble, essayer d'abord `http://jbme.h4ck.kr` dans Safari, sur l'iPad : ce site tiers, cité par
[le guide](https://ios.cfw.guide/installing-amethyst/), relance un jailbreak déjà installé.

Sinon, installer Amethyst depuis le Mac :

1. Télécharger le fichier `.ipa` depuis [le dépôt d'Amethyst](https://github.com/staturnzz/amethyst/releases).
2. Installer [Sideloadly](https://sideloadly.io/) et brancher l'iPad en USB.
3. Y glisser le `.ipa` et lancer l'installation avec un compte Apple **secondaire** : son mot de passe est demandé.
   Ne connecter ce compte ni sur l'iPad ni sur le Mac.
4. Sur l'iPad, dans Réglages > Général > Gestion de l'appareil, toucher l'adresse du compte, puis **Faire confiance**.
   L'iPad doit avoir accès à Internet.
5. Ouvrir Amethyst, toucher **Jailbreak**, puis rouvrir dustyPad.

Avec un compte gratuit, l'app expire au bout de 7 jours. Le jailbreak reste actif jusqu'au prochain redémarrage ;
il faut ensuite refaire ces étapes. Ne supprimer ni Sileo ni Activator, et ne pas réinitialiser l'iPad.

## Dépannage

| Message | Piste |
|---|---|
| SSH fermé : relance le jailbreak | L'iPad a redémarré : ouvrir Amethyst et toucher Jailbreak |
| iPad injoignable | iPad éteint, IP changée, ou accès refusé dans Réglages Système > Confidentialité et sécurité > Réseau local |
| iPad injoignable, alors que dustyPad s'affiche | SSH bloqué sur l'iPad : le redémarrer, puis relancer le jailbreak |
| Accès à configurer | Cliquer sur Configurer… |
| Activator absent de l'iPad | L'installer depuis Sileo |
| L'identité de l'iPad a changé | Normal si l'iPad a été restauré : `ssh-keygen -R <IP>`, puis Configurer… |

Journal : `~/Library/Logs/MyPadDock.log`. Clé SSH : `~/.ssh/dustypad_ipad`.

## Désinstaller

Désactiver **Ouvrir au démarrage**, quitter l'app, puis la mettre à la Corbeille.

## Développement

`./build.sh` compile l'app dans `build/`.

Pour simuler une nouvelle version de dustyPad, quitter MyPadDock puis :

```bash
open /Applications/MyPadDock.app --args -simulateUpdate 1.11.0
```

Quitter et rouvrir l'app normalement arrête la simulation.

| Fichier | Rôle |
|---|---|
| `PadController.swift` | Écoute macOS et décide des ordres |
| `PadClient.swift` | Envoie les ordres à l'iPad en SSH |
| `PadFinder.swift` | Cherche les iPad sur le réseau |
| `PlugSync.swift` | Recale les boutons dustyPad sur l'état des prises |
| `PressWatcher.swift` | Repère les appuis sur les boutons des prises |
| `CoverRelay.swift` | Relaie dustyPad en ajoutant l'affichage custom |
| `PageVersion.swift` | Recharge la page du pad après une mise à jour de MyPadDock |
| `SeekScript.swift` | Fait avancer chaque seconde la position du morceau |
| `AudioOutputs.swift` | Quitte les sorties audio exclues et gère le mode Vinyle |
| `MusicPause.swift` | Met Music en pause |
| `PlaylistAdder.swift` | Ajoute le morceau affiché à une playlist de Music |
| `PlaylistScript.swift` | Ajoute le bouton + à côté du titre |
| `ShazamApp.swift` | Ouvre et ferme l'app Shazam avec le mode Vinyle |
| `TitleScript.swift` | Fait défiler les titres trop longs |
| `VinylListener.swift` | Écoute le disque et prépare son affichage sur le pad |
| `VinylScript.swift` | Adapte la page en mode Vinyle : pochette agrandie, disque et bouton de synchronisation |
| `VinylRecord.swift` | Déduit l'album et prévoit la prochaine écoute |
| `VinylCatalog.swift` | Cherche albums et pochettes dans le catalogue d'Apple |
| `DustyPadUpdates.swift` | Prévient quand une nouvelle version de dustyPad sort |
| `MusicArtwork.swift` | Vérifie que le morceau en cours a une pochette |
| `MenuBarIcon.swift` | Dessine l'icône de la barre des menus |
| `PadIcon.swift` | Dessine l'icône de la version custom sur l'iPad |
| `PanelView.swift` | Panneau de la barre des menus |
| `SettingsView.swift` | Fenêtre Réglages et ses quatre onglets |
| `GuideView.swift` | Guide de configuration de l'iPad |
| `Prefs.swift` | Réglages enregistrés et volumes montés |

L'app est signée localement, sans compte développeur Apple. Téléchargée depuis Internet, elle devra être
autorisée dans Réglages Système > Confidentialité et sécurité.
