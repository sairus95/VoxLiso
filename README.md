# VoxLiso

Application **Android et iPhone** qui lit à voix haute les sous-titres affichés sur une télévision ou un écran d'ordinateur.

Créée par **Arnauld Dodard**.

On pointe la caméra du téléphone vers l'écran, on place la bande jaune sur les sous-titres, on appuie sur **« Lire les sous-titres »**, et le téléphone les dit à voix haute au fur et à mesure.

Langues : **français, allemand, espagnol, italien, anglais, portugais**, et aussi **néerlandais, polonais, roumain, suédois, danois, norvégien, finnois, tchèque, slovaque, hongrois, turc, catalan, croate, chinois, japonais, coréen**.

---

## Fonctionnement

```
Caméra (≈3 images/s) ──► Reconnaissance du texte ──► Zone des sous-titres ──► Nettoyage ──► Détection des nouveaux sous-titres ──► Voix
                          (Google ML Kit, sur le       (bande jaune réglable)   ([Musique], ♪,     (lu une seule fois,             (voix du téléphone,
                           téléphone, hors ligne)                              tirets de dialogue)  même s'il reste affiché)        dans la langue choisie)
```

- **Tout se passe sur le téléphone** : pas d'internet, pas de serveur, aucune image envoyée.
- **Un sous-titre n'est lu qu'une fois**, même s'il reste affiché plusieurs secondes et même si la caméra le relit avec de petites erreurs.
- **Sous-titres en direct** (journaux TV qui défilent mot par mot) : seule la partie nouvelle est lue.
- Les lignes reconnues sont **encadrées en vert** si elles sont dans la bande jaune (lues), **en orange** si elles sont en dehors (ignorées).
- **Historique** (🕘 en haut) : toutes les phrases lues, avec l'heure ; touchez-en une pour la réentendre, ou copiez-la. Le bouton ↻ à côté du dernier sous-titre le répète.
- **Tutoriel** au premier lancement (à revoir dans Réglages > Accessibilité).
- **Mode grands boutons** (Réglages > Accessibilité) : textes et boutons agrandis, bouton « Répéter », boutons Monter / Descendre / Agrandir / Réduire pour placer la zone sans glisser (affichés aussi avec TalkBack ou VoiceOver), annonces vocales et vibration à chaque sous-titre.
- **Écran du téléphone** (Android) : lit les sous-titres des vidéos regardées sur le téléphone lui-même (YouTube, navigateur, vos vidéos), sans caméra. Appuyez sur « Lire », autorisez la capture de l'écran, puis ouvrez la vidéo ; pour arrêter, notification VoxLiso > Arrêter. **Netflix, Disney+ et Prime Video protègent leur écran : leurs sous-titres ne peuvent pas être lus.** Pas disponible sur iPhone.
- **Tester sur une photo** (icône de scanner en haut) : prend une photo et affiche tout le texte trouvé. Pratique pour vérifier que la caméra lit bien.
- **Bips pour cadrer la télé** (Android, réglage activé d'office en mode grands boutons) : avant la lecture, un bip à chaque image où du texte est dans la zone jaune, de 440 Hz (texte flou, lointain) à 1320 Hz (bien lisible, d'après la confiance de ML Kit). Pour viser la télé sans regarder l'écran.
- **Sous-titres brefs** : un sous-titre vu sur une seule image (affiché moins d'une seconde) est dit quand même si au moins 80 % de ses mots sont dans le dictionnaire de la langue, et s'il n'est pas le début du sous-titre suivant.
- **Pause / Reprendre** : bouton sous « Arrêter la lecture » et dans une notification (avec « Arrêter »), en mode caméra comme en mode écran du téléphone. En pause, plus d'analyse ni de voix, mais la caméra ou la capture restent prêtes. Le volet des notifications n'arrête plus la lecture caméra (seul le passage en arrière-plan l'arrête).
- **Profils de zone** (mode caméra) : « Enregistrer cette zone » sous « Repérer les sous-titres » garde la zone jaune, le zoom et la luminosité sous un nom (« Télé du salon », « Ordinateur »…) ; un toucher sur la puce les retrouve, un appui long la supprime (8 profils au plus).
- **Voix seulement dans les écouteurs** (Android, réglage) : sans écouteurs Bluetooth, à fil, USB ou appareil auditif, la voix (et les bips) restent coupés ; s'ils se déconnectent, la voix s'arrête aussitôt au lieu de passer sur le haut-parleur.
- **Sous l'image** (depuis le 14/12/2026, demande « garde juste la grosseur des sous-titres, pour savoir s'il faut zoomer ») : seulement la **taille des sous-titres** et le conseil (« trop petits : zoomez ou rapprochez le téléphone », « un peu petits », « bonne taille, pas besoin de zoomer », « très gros : dézoomez si des mots sont coupés »), lue par TalkBack ; rien en mode écran du téléphone. Le **diagnostic détaillé** (version, taille et vitesse des images, lignes, texte lu, voix…) revient avec Réglages > « Diagnostic détaillé ». Avant : Le **diagnostic** s'affiche en permanence dans un cadre sous l'image, sur le fond de l'application (depuis le 25/11/2026, plus de bouton 🐞) : version, format d'image, nombre de lignes trouvées, lecture renforcée, sous-titres non dits, texte lu. En portrait, il est en tête des commandes et défile avec elles ; l'aperçu prend juste la hauteur de l'image.

### Réglages disponibles
| Réglage | Effet |
|---|---|
| Langue (Auto / langue du téléphone) | Deux boutons sur l'écran principal (depuis le 25/11/2026) : **Auto** (par défaut) reconnaît la langue de chaque sous-titre parmi 22 langues et le lit dans sa langue, avec la bonne voix ; l'autre bouton, la **langue du téléphone** (réglages d'Android ou d'iOS, français si le téléphone est dans une langue non lue), impose cette langue. Une autre langue choisie avec l'ancienne barre (FR, DE, ES…) revient à Auto. Quand la traduction est active (désactivée pour l'instant) : **Réglages > Langues des sous-titres** coche les langues lues telles quelles, les autres sont traduites. Depuis la v1.0.101 : un texte en lettres latines n'est jamais lu en chinois, japonais ou coréen (ML Kit croyait parfois voir du japonais « en lettres latines » dans des répliques courtes, et la voix japonaise épelait les mots lettre par lettre), et il faut trois répliques courtes de suite (ou deux qui font 24 lettres) pour changer de langue. Une image « en miettes » (lettres seules à la suite, pendant un changement de sous-titre) n'est pas lue. |
| Chinois, japonais, coréen | Moteurs de reconnaissance ML Kit dédiés (ils lisent aussi l'alphabet latin), choisis tout seuls en touchant ZH, JA ou KO, ou dans **Écriture des sous-titres**. Texte sans espaces : comparaison et vote caractère par caractère, lignes réunies sans espace, ponctuation 。，、 reconnue, temps de parole compté triple pour la vitesse automatique. Caméra et écran du téléphone. |
| Zone des sous-titres | Bande jaune à déplacer / agrandir avec le doigt. Seul le texte dedans est lu (le logo de la chaîne, l'heure… sont ignorés). |
| Sous-titres en haut | Quand rien n'est lu dans la zone, VoxLiso lit aussi la même bande de l'autre côté de l'image (cadre en pointillés) : sous-titres placés en haut quand le bas est pris par un texte, un nom ou un générique. Texte fixe ignoré là aussi. Mode écran : en plein écran seulement. Réglage « Sous-titres en haut de l'image » (activé). |
| Repérer les sous-titres | Bouton qui observe l'écran quelques secondes (jusqu'à 12 s ; 30 s en mode écran du téléphone) et place la zone autour du texte qui change, en écartant le texte fixe. |
| Lecture renforcée | Pendant la lecture, chaque image est relue une 2e fois sur la zone recadrée, contrastée (niveaux étirés) et agrandie (jusqu'à 1600 px). |
| Lecture par vote | Un sous-titre est lu sur plusieurs images (et deux fois par image) ; les lectures sont comparées **mot à mot** et, pour chaque mot, on garde la variante la plus vue, en préférant les vrais mots de la langue (dictionnaire) et ceux que ML Kit lit avec assurance (Android). Si les lectures ne sont pas d'accord, VoxLiso attend une image de plus pour départager (le sous-titre est dit quand même s'il disparaît entre-temps). |
| Ponctuation | Depuis la v1.0.104, la ponctuation, qui donne à la voix ses pauses et ses questions, est réparée et toujours lue : « Viensl » ou « Viens1 » → « Viens! », « Pourquoi7 » → « Pourquoi? », « Oui,mais » → « Oui, mais », « j' ai » → « j'ai », « Bon. alors » → « Bon, alors », en espagnol « iQué haces? » → « ¿Qué haces? » et le « ? » de fin rajouté s'il manque. Un « 7 » après un mot qui annonce un nombre (« Saison 7 », « vers 7 ») et le point d'une heure ou d'un prix (« ¿A las 3.30? ») sont gardés. Dans la lecture par vote, la ponctuation est votée à part : un signe vu dans au moins un tiers des lectures est gardé (la reconnaissance perd souvent ces petits signes, mais n'en invente presque jamais). |
| Correction | Mots mal lus corrigés avec un dictionnaire par langue (confusions « rn »/« m », « 1 »/« l »…, accents oubliés). Listes : FrequencyWords (Hermit Dave), corpus OpenSubtitles2018, CC BY-SA 4.0 — voir `assets/dict/LICENCE.md`. |
| Mots épelés ou mal lus | Depuis le 19/12/2026 (« certains mots sont mal lus ou épelés ») : **apostrophe perdue** remise (« j ai », « jai » → « j'ai », « c est », « cest » → « c'est », « daccord » → « d'accord », « a t il » → « a-t-il » ; anglais « I m », « don t », « dont », « Im » → « I'm », « don't ») — la voix disait « ji, ai » ; **police aux lettres espacées** (« J e n e s a i s p a s ») et **plusieurs mots collés** (« tuvasbien ») recoupés en mots ; **chiffres à la place de lettres** (« c0ul0ir », « s0n », « l1re » → « couloir », « son », « lire » ; « 1er », « 10h30 », « 4x4 » gardés) ; une lettre lue pour une autre (« maisom » → « maison », pas sur un nom) ; lettres pleine largeur, ligatures (« ﬁ ») et lettres cyrilliques déguisées rendues lisibles ; petit mot sans voyelle (« rn », bruit de lecture) retiré, abréviations et onomatopées gardées (« Mme », « Hmm »), « Pfffff » → « Pff ». En mode Auto, un sous-titre fait à 85 % de mots de la langue en cours la garde (une réplique française n'est plus lue avec une voix italienne ou portugaise). Après l'export des mots appris d'un joueur (19/12) : lettres vietnamiennes renvoyées à la place des accents français ramenées au français (« prết », « cộté », « télėphone » → « prêt », « côté », « téléphone ») ; apostrophe lue comme une lettre (« ciest », « jfai » → « c'est », « j'ai ») ; « à » collé à un verbe (« aouvrir » → « à ouvrir ») ; « nême » → « même » ; les « erreurs apprises » qui perdaient l'élision (« jadore » → « adore », « nimporte » → « importe ») ne sont plus apprises, appliquées ni partagées. 2e export (19/12 au soir) : « œ » lu « ce » (« sceur » → « soeur »), « à » collé à la fin d'un mot (« Donnieà » → « Donnie à »), erreurs apprises périmées (lettres vietnamiennes, plus possibles depuis la 1.1.034) ignorées. |
| Texte fixe ignoré | Un texte qui ne change pas pendant plus de 20 s (logo de chaîne, heure, menu) n'est pas lu ; il est encadré en gris. |
| Seulement les sous-titres | Activé par défaut (v1.0.93, rendu bien plus tolérant en v1.0.97). Menus, panneaux et enseignes de l'image, bandeaux, heure, numéros de chaîne, adresses web et mots-dièse ne sont pas lus. Avant d'avoir appris : un texte est lu s'il passe par le milieu de la zone (ou en est proche), ou si c'est une vraie phrase, sauf si l'image est pleine de texte (menu, page, générique). Après 3 sous-titres dits : seulement le texte d'à peu près la même taille et à la même place (une vraie phrase décalée reste lue). Une ligne coupée en deux par la lecture compte comme une seule. Si le téléphone bouge, l'aspect est réappris ; si rien n'est lu pendant 10 s alors que du texte est écarté, il est oublié. Ce qui est écarté est encadré en gris ; le diagnostic donne la raison (« pas centré », « autre taille », « penché », « menu ou page », « heure, sigle ou adresse », « mots inconnus »). |
| Jeux vidéo | Depuis le 06/12/2026 (retour sur GTA 6 : « souvent l'application loupe des phrases ») : les noms des personnages (« Lucia », « Jason », « LUCIA : ») ne font plus rater un sous-titre bref ou rapide ; une réplique courte redite après 3 s est dite de nouveau ; l'interface du jeu dans les coins (carte, munitions, notifications) ne fait plus croire à un menu, et une vraie phrase au milieu de la zone est lue même quand l'image est chargée. Le diagnostic compte les « sous-titres vus trop peu de temps, non dits ». |
| Image figée | Depuis le 10/12/2026 (« si l'image est fixe, il faut lire une fois les sous-titres, là elle ne s'arrête pas ») : tant que le dernier sous-titre dit reste à l'écran (pas de vrai blanc d'environ 1 à 2 s), il n'est jamais redit, même si la lecture varie un peu d'une image à l'autre ou si le filtre du texte fixe le cache puis le laisse repasser. |
| Mots et phrases écourtés | Depuis le 10/12/2026 (« beaucoup de mots sont mal lus et l'application écourte » : fin des mots et fin des phrases, jeu vidéo à la caméra) : la fin d'une phrase qui apparaît après coup (2e ligne, texte qui s'affiche) est dite, à tout moment tant que le sous-titre reste à l'écran ; au vote, quand une lecture a coupé la fin d'un mot (« ami » / « amis »), la forme longue l'emporte à égalité ; la lecture renforcée n'est plus sautée que si ML Kit est très sûr de chaque mot (0,85). |
| Caméra haute définition (essai) | Android, désactivée par défaut (11/12/2026). Le module caméra habituel ne donne que des images de 1280 × 720, quel que soit le réglage : les petits sous-titres (jeux vidéo, télé lointaine) ont trop peu de pixels. Activée, VoxLiso utilise CameraX en 1920 × 1080 (le diagnostic affiche la taille des images) ; chaque image est plus longue à lire. Si plus rien n'est détecté, la désactiver. Les sous-titres de moins de 18 pixels de haut sont signalés (diagnostic, et une phrase dite au début de la lecture) : zoomer ou rapprocher le téléphone. |
| Niveau à bulle | Depuis le 14/12/2026 (« rajoute un niveau à bulle pour aligner le cadre et la télé ») : en haut de l'image de la caméra, un tube avec une bulle (accéléromètre) ; bulle au milieu et verte = téléphone droit (≤ 1°), jaune jusqu'à 3°, rouge au-delà ; l'angle est écrit dessous. Une vibration quand le téléphone devient droit. En mode grands boutons, avant la lecture, la voix dit « Droit » ou « Penché à gauche, 4 degrés ». Lu par TalkBack. Téléphone à plat : « Redressez le téléphone ». Réglage « Niveau à bulle » (activé). |
| Phrases longues | Depuis le 14/12/2026 (« quand les phrases sont trop longues, l'application ne suit pas ») : avec la vitesse automatique, un long sous-titre est dit un peu plus vite dès le début (jusqu'à +15 %) au lieu d'attendre que le suivant arrive ; et VoxLiso apprend pendant la lecture le rythme des sous-titres (caractères par seconde jusqu'au sous-titre suivant) et la vitesse réelle de la voix (mesurée depuis le vrai début de la parole). Quand la voix commence un sous-titre plus d'1,5 s après son apparition, elle suit ce rythme. Sans sous-titre suivant déjà en attente, la voix ne dépasse jamais +25 % : au-delà, elle avalait des mots (retour du 14/12 sur un jeu vidéo, « voix trop rapide », v1.1.031) ; avec des sous-titres en attente, ×1,8 au plus comme avant. Le diagnostic détaillé affiche « Rythme : sous-titres 18 car./s, voix 14 car./s → ×1,25 ». |
| Apprendre les mots des films | Activé par défaut. Une intelligence artificielle, sur le téléphone, apprend au fil des films : les mots absents du dictionnaire mais lus souvent et sans hésiter (noms des personnages, des lieux), les erreurs de lecture que le vote corrige souvent (« rnaison » → « maison ») et les suites de mots des sous-titres nets. **Robuste** : preuves comptées par image ; 3 sous-titres pour un nom, 4 pour un mot ordinaire, 6 pour un mot qui ressemble à un mot connu ; mot d'abord « à confirmer » (la correction n'y ramène rien avant 3 confirmations) ; mot contredit par les lectures oublié tout seul et plus jamais appris (comme un mot oublié à la main) ; erreur retirée si le mot est ensuite lu sans hésiter ; 15 mots nouveaux au plus en 10 minutes ; rien d'appris quand la langue vient de changer. Les réglages montrent les mots appris (« ? » = à confirmer) et « Tout oublier ». Rien n'est envoyé. |
| Exporter / importer mes mots | Sous « Apprendre les mots des films ». **Exporter** envoie, par la feuille de partage du téléphone (e-mail, message…), un fichier `voxliso-mots-AAAA-MM-JJ.json` avec seulement ce qui est sûr : mots confirmés, erreurs de lecture retenues, et mots rejetés (oubliés ou contredits). Jamais de phrase ni de suite de mots. **Importer** ajoute les mots d'un tel fichier, « à confirmer » : reconnus tout de suite, oubliés tout seuls si les lectures du téléphone les contredisent ; les mots oubliés à la main ne sont pas réimportés. Format décrit dans `lib/word_pack.dart`, prévu pour un futur serveur. |
| Mots partagés | Sous « Exporter / importer ». **Recevoir les mots des autres utilisateurs** (activé) : une fois par jour, la liste commune `shared/mots-communs.json` est téléchargée depuis ce dépôt (mots appris sur au moins 3 téléphones, « à confirmer »). **Partager mes mots appris (anonyme)** (désactivé tant que l'utilisateur n'a pas accepté ; la question est posée une fois, juste après le tutoriel, ou à la première ouverture après la mise à jour) : une fois par jour au plus, les mots sûrs partent vers le relais (`relay/`, Cloudflare) ; désactiver les efface. Chaque nuit, la tâche « Liste commune des mots » fusionne les listes et propose la nouvelle liste commune. Voir `shared/README.md`. |
| Modèle de langue | Suites de 2 et 3 mots : fournies avec l'application pour le français, l'anglais, l'allemand, l'espagnol et l'italien (`assets/lm/`, listes Google Books n-gram d'orgtre, **CC BY 3.0**, voir `assets/lm/LICENCE.md` ; `tool/lm/build_base_lm.py`), puis apprises sur les sous-titres nets. Le vote entre lectures et la correction préfèrent le mot qui s'enchaîne avec ses voisins (« je ne sais pas » plutôt que « je ne sait pas »). |
| Bouts de phrase | Avec « Corriger les erreurs de lecture ». VoxLiso reconnaît des morceaux de phrase connus (expressions courantes des dialogues écrites pour FR, EN, DE, ES, IT, PT, et suites de 3 mots de la base de départ) : un mot inconnu à l'intérieur est réparé grâce aux mots bien lus autour (« qu'est-ce qne tu fais » → « que »), les accents d'une expression sont remis sur les fautes fréquentes (« Ca va » → « Ça va »), et un mot coupé en deux est recollé (« aujour d'hui » → « aujourd'hui »). Un mot du dictionnaire n'est jamais changé. `lib/phrase_book.dart`. |
| Mal lu | Pendant la lecture, bouton « Mal lu » (aussi dans la notification sur Android), confirmé à voix haute (« Noté : mal lu ») : le dernier sous-titre dit est noté avec le texte lu avant corrections, les lectures brutes, les corrections faites et, en mode caméra, une image de l'écran (PNG en niveaux de gris) pour voir ce qui était écrit. Réglages > « Lectures signalées » : taux d'erreur sur 7 jours (signalements ÷ sous-titres lus), liste, « Envoyer les signalements », « Effacer ». Les mots appris encore à confirmer et les erreurs apprises appliquées de ce sous-titre perdent de leur confiance. Rien n'est envoyé sans l'utilisateur. `lib/misread.dart`. |
| Évolution de l'IA | Réglages > « Évolution de l'IA » : pour chaque session (une lecture, du bouton « Lire » à « Arrêter », même courte ; relancée moins de 15 minutes après, c'est la même session ; avant le 19/12/2026 : par « film » de 10 sous-titres au moins), part des mots reconnus parmi les mots dits, réparations de l'IA par type (erreurs apprises, bouts de phrase, corrections), mots appris et mots oubliés parce que faux, « Mal lu » ; graphique des 8 dernières semaines (lu par le lecteur d'écran), tableau par semaine, résumé à écouter. Tout reste sur le téléphone. `lib/ai_stats.dart`, `lib/ai_stats_screen.dart`. |
| Banc d'essai de l'IA | À chaque version, GitHub lit des dialogues de référence abîmés comme par la caméra (lettres confondues, accents perdus, mots coupés ou collés, 1 à 3 lectures) en 6 langues, avec toute la chaîne de correction, dans 4 situations : IA coupée, base de départ seule, après 1 film, après 10 films. Note = % de mots justes ; affichée dans le résumé de la compilation et les notes de version, enregistrée dans `benchmark/history.csv`, courbe dans [`benchmark/courbe.svg`](benchmark/courbe.svg) ; alerte si une note baisse de plus d'un point. Diagnostic : les mots encore faux, rangés par type de dégât (lettres confondues, accent perdu, lettre perdue ou en trop, mot coupé, mots collés, ou « aucun dégât » si la correction a abîmé un mot juste), avec des exemples, dans [`benchmark/erreurs.md`](benchmark/erreurs.md). `test/benchmark_test.dart`, `test/bench/`, `tool/bench/report.py`. |
| Écran noir | VoxLiso Plus, en option (désactivé par défaut) : pendant la lecture (caméra), après 8 s sans toucher l'écran, il passe au noir (luminosité au minimum sur Android) ; le toucher le rallume. |
| Mises à jour | Android : VoxLiso vérifie les nouvelles versions sur GitHub (au plus toutes les 6 h). Depuis le 21/12/2026, **bouton de mise à jour en haut à gauche de l'écran principal** : une pastille rouge s'allume quand une version est trouvée, et un appui lance la mise à jour ; sans pastille, un appui recherche une version (« VoxLiso est à jour », ou la version trouvée avec « Mettre à jour »). Toujours aussi dans les réglages, sous « Rechercher une mise à jour ». Téléchargement par le gestionnaire de téléchargements d'Android (il continue écran éteint ou VoxLiso fermé, reprend après une coupure de réseau, progression dans les notifications ; « Masquer » ferme la fenêtre), puis installation après confirmation, dès que VoxLiso est à l'écran. Le fichier téléchargé est effacé une fois la nouvelle version installée. |
| Zone centrée | La zone de lecture est un rectangle centré (15–85 % de la largeur par défaut) : le texte des côtés (logos, heure, décor) est ignoré. Poignées jaunes sur les 4 côtés. |
| Vue 16:9 | Par défaut, l'aperçu est au format des télés (16:9), téléphone debout comme couché. Debout, il montre la bande centrale de l'image ; seul le texte visible est lu. Désactivable dans les réglages (vue 9:16). |
| Zoom | Pour « rapprocher » une télé éloignée. Depuis le 21/12/2026 : bouton **−**, barre de réglage, valeur (« ×1,5 ») et bouton **+** ; chaque bouton avance d'un demi-zoom et se désactive au bout ; la valeur est lue par TalkBack (et dite par la voix en mode grands boutons, hors lecture). |
| Luminosité | **Automatique** depuis le 03/12/2026 : la caméra mesure la lumière et fait la mise au point sur la zone jaune (plutôt que sur toute la pièce), et baisse d'elle-même la luminosité quand la zone des sous-titres est brûlée (blanc), puis la remonte si l'image devient trop sombre. Le curseur reste possible : déplacé, il règle la luminosité à la main ; remis au milieu, l'automatique revient. Le diagnostic affiche « Luminosité automatique : -1,0 » quand elle a été baissée. |
| Voix | **Moteur de voix** au choix sur Android (Google, Samsung…), bouton **Installer d'autres voix**, **hauteur** réglable (grave / aiguë) pour chaque voix. Par langue : une voix, à écouter avec ▶. Sur iPhone, nom, homme/femme et voix « améliorées » ; sur Android, qualité seulement (écouter pour choisir). Par défaut : la voix la plus naturelle installée ; depuis la v1.0.68, les voix robotiques ou à effet de l'iPhone (Eddy, Flo, Grandma, Albert, Zarvox…) et les anciens moteurs Pico / eSpeak ne sont jamais choisis automatiquement (marqués « robotique » dans la liste). **Lecture plus naturelle** (v1.0.68, `lib/speech_text.dart`) : un sous-titre tout en MAJUSCULES est lu en minuscules (sinon certains mots sont épelés), sigles courants gardés (FBI, SNCF…) ; nom du personnage en tête (« JEAN : ») retiré ; points de suspension de début retirés, « Je...je » lu avec une courte pause ; « !!! » réduit, guillemets retirés, tiret d'incise lu comme une virgule. L'historique garde le texte de l'écran. |
| Dialogues | Lus d'une seule voix. L'option « Une voix par personnage » a été retirée le 02/12/2026 (« l'application a du mal à suivre les dialogues ») ; les tirets de dialogue, même mal lus par la caméra (« ~ », « _ », « • »), servent encore à séparer les répliques par un point. |
| Traduction | **De retour le 29/12/2026, en temps réel** (« essaie de coller aux sous-titres avec une traduction en temps réel » ; coupée du 24/11 au 29/12, v1.0.65 à v1.1.039). Au 1er lancement, « Lire les sous-titres en » prend la langue du téléphone si rien n'était choisi : un sous-titre dans une autre langue est dit traduit (« Langue d'origine » remet la lecture telle quelle). **Traduction en temps réel** (réglage, activé) : chaque sous-titre est traduit dès qu'il est lu, sans attendre la suite d'une phrase coupée (avant : jusqu'à 3,5 s) ; DeepL et le traducteur du téléphone partent ensemble, DeepL est pris s'il répond en 0,7 s, sinon le téléphone (avant : DeepL attendu jusqu'à 8 s) ; un sous-titre n'attend plus que le précédent soit traduit (ils restent dits dans l'ordre) ; un même texte n'est traduit qu'une fois. `--dart-define=TRANSLATION=false` coupe la traduction (`kTranslationEnabled`, `lib/version.dart`). Lire les sous-titres traduits en français, allemand, espagnol, italien, anglais ou portugais. **DeepL d'abord** quand une clé est là (clé intégrée à l'APK : traductions les plus naturelles ; DeepL reconnaît lui-même la langue source ; mis en pause 1 min sans réseau, 6 h si quota épuisé ou clé refusée), puis Azure, puis le **traducteur du téléphone**, gratuit, sans clé, sans limite et sans internet : sur **Android**, le traducteur de Firefox (Bergamot, modèles de Mozilla, ≈35 Mo par sens, passage par l'anglais : allemand → anglais → français), téléchargé tout seul en Wi-Fi au premier besoin ou depuis les réglages ; sur **iPhone** (iOS 18 ou plus), la traduction d'Apple (iOS demande de confirmer le téléchargement de chaque langue). Téléphones sans ce traducteur (Android 32 bits, iOS 17 ou moins) : traduction ML Kit, chaque langue téléchargée une fois (≈30 Mo). **Option Microsoft Azure Translator** (après DeepL, avant le téléphone) : avec une clé du palier gratuit F0 (2 millions de caractères par mois, renouvelés ; ressource « Translator » sur portal.azure.com), traduction en ligne ; quota du mois atteint → traducteur du téléphone. Clé et région intégrables à l'APK par les secrets GitHub `AZURE_TRANSLATOR_KEY` et `AZURE_TRANSLATOR_REGION` (région vide ou `global` pour une ressource globale), ou à saisir dans les réglages. **Option DeepL** : avec une clé DeepL (formule gratuite « API Developer » : 1 million de caractères au total ; l'ancienne formule « API Free » n'est plus proposée), traduction en ligne de meilleure qualité, retour automatique au traducteur du téléphone sans réseau ou quota épuisé (ses langues se téléchargent en Wi-Fi pendant que DeepL traduit). Une clé peut être **intégrée à l'APK** sans l'écrire dans le code : secret GitHub `DEEPL_KEY`, ajouté à la compilation (`--dart-define`). Une clé saisie dans les réglages la remplace. Jamais intégrée à la version boutique. |
| Phrases coupées | Seulement si « Traduction en temps réel » est coupée. Quand une phrase est répartie sur deux sous-titres (« Je pense que… » / « …tu as raison »), elle est traduite en entier plutôt qu'en deux morceaux : un sous-titre qui finit par « … », une virgule ou un petit mot (« que », « the », « und »…) attend la suite jusqu'à 3,5 s. Pas de regroupement si le sous-titre suivant est une nouvelle réplique (tiret). Seulement pendant la traduction. |
| Vitesse de la voix | De x0,5 à x2. **Vitesse automatique** (activée par défaut) : quand les sous-titres défilent plus vite que la voix, elle accélère un peu dès qu'un sous-titre attend (jusqu'à +40 %, et +80 % si elle décroche, par paliers ; plus tôt depuis la v1.0.89) pour ne pas prendre de retard, puis revient doucement à la vitesse choisie. Une phrase n'est abandonnée que si la voix a plus d'environ 15 s de retard (400 caractères en attente depuis la v1.0.87, 240 avant ; avant la v1.0.62 : dès 4 répliques en attente). « voix accélérée ×1,2 » s'affiche pendant ce temps. |
| Réactivité | Rapide / Normale / Stable (Stable = moins d'erreurs si le téléphone bouge). En Rapide et Normale (depuis la v1.0.89), un sous-titre **net** (tous ses mots dans le dictionnaire de la langue, ML Kit sûr de lui) est dit dès la première image où il apparaît, sans 2e lecture renforcée ni image de confirmation ; s'il finissait d'apparaître, la suite est dite juste après. Le diagnostic affiche « Voix : x s après l'apparition du sous-titre (moyenne y s) ». |
| Mode photo | Analyse de vraies photos au lieu de la vidéo : plus lent, mais plus fiable sur certains téléphones. |
| Couper la phrase en cours | Passe directement au nouveau sous-titre si la voix est en retard. |
| Ignorer les descriptions sonores | Ne lit pas `[Musique]`, `(rires)`, `♪`. |

---

## Obtenir l'application

### Télécharger l'APK Android déjà compilé
Sur le téléphone Android, ouvrez **https://github.com/sairus95/VoxLiso/releases/latest**, touchez **VoxLiso.apk**, puis autorisez « l'installation depuis cette source ». Chaque modification envoyée sur GitHub recompile l'application et publie une nouvelle version à cette adresse.

**Numéros de version.** Depuis l'intégration de l'IA (apprentissage des mots des films, 28/11/2026), les versions sont numérotées **1.1.000, 1.1.001…** (renommées le 01/12/2026). Les versions renommées gardent dans l'application le numéro avec lequel elles ont été compilées :

| Release | Numéro affiché dans l'application | Release | Numéro affiché dans l'application |
|---|---|---|---|
| 1.1.000 | 1.0.99 | 1.1.006 | 1.0.114 |
| 1.1.001 | 1.0.101 | 1.1.007 | 1.0.116 |
| 1.1.002 | 1.0.104 | 1.1.008 | 1.0.118 |
| 1.1.003 | 1.0.107 | 1.1.009 | 1.0.121 |
| 1.1.004 | 1.0.109 | 1.1.010 | 1.0.123 |
| 1.1.005 | 1.0.111 | 1.1.011 | 1.0.127 |

À partir de la 1.1.012, le numéro de la page Releases et celui de l'application sont les mêmes.

### Option A — Android, compiler sur votre propre compte GitHub
1. Créez un compte gratuit sur [github.com](https://github.com) et un nouveau dépôt (« New repository »).
2. Envoyez-y le contenu de ce dossier (bouton « Add file » > « Upload files », glissez tous les fichiers, y compris le dossier `.github`).
   Si le dossier `.github` n'apparaît pas (dossier caché sur Mac/Windows) : « Add file » > « Create new file », tapez le nom `.github/workflows/build.yml` et collez-y le contenu de ce fichier.
3. Ouvrez l'onglet **Actions** : la compilation démarre toute seule (≈10 min).
4. Cliquez sur l'exécution terminée, puis téléchargez **voxliso-android** dans « Artifacts ». Dézippez : vous obtenez `app-release.apk`.
5. Envoyez l'APK sur le téléphone Android, ouvrez-le et autorisez « l'installation depuis cette source ».

### Option B — Sur votre ordinateur (Android et iPhone)
Prérequis : [Flutter](https://docs.flutter.dev/get-started/install) (version 3.44 ou plus récente). Pour l'iPhone : un **Mac** avec **Xcode**.

```bash
cd VoxLiso
flutter create --platforms=android,ios --org com.voxliso --project-name voxliso .
dart run tool/setup.dart        # ajoute les autorisations caméra / voix et les versions minimales
flutter pub get
flutter test                    # vérifie la logique de détection des sous-titres
flutter run                     # téléphone branché en USB
```

- **APK Android** : `flutter build apk --release` → `build/app/outputs/flutter-apk/app-release.apk`
- **iPhone** : ouvrez `ios/Runner.xcworkspace` dans Xcode, choisissez votre compte Apple dans *Signing & Capabilities*, branchez l'iPhone et cliquez ▶. Avec un compte Apple gratuit, l'app doit être réinstallée tous les 7 jours ; pour la distribuer (App Store, TestFlight), il faut le programme développeur Apple (99 €/an).

Configuration minimale : Android 7.0 ou plus, iOS 15.5 ou plus.

---

## VoxLiso Plus et publication dans les boutiques

**VoxLiso Plus** est un achat unique (sans abonnement) qui débloque la **traduction**, le **choix des voix** (voix de chaque langue, moteur, hauteur), l'**écran noir pendant la lecture**, la **lecture de l'écran du téléphone** et, depuis le 30/11/2026, le **repérage automatique des sous-titres**, la **lecture renforcée**, l'**historique** (les phrases sont gardées sans Plus et apparaissent dès l'achat) et les **sous-titres en haut de l'image** (zone miroir). La lecture des sous-titres avec la caméra reste gratuite, avec la voix la plus naturelle du téléphone, la vitesse réglable et les **bips pour cadrer la télé** (de nouveau gratuits depuis le 01/12/2026).

- Seule la **version des boutiques** (compilée avec `--dart-define=STORE_BUILD=true`) demande l'achat. L'APK publié sur GitHub et les compilations sur l'ordinateur ont toutes les fonctions débloquées.
- Produit à créer, avec l'identifiant **`voxliso_plus`** (produit **non consommable**) :
  - Play Console > Monétiser > Produits > Produits intégrés ;
  - App Store Connect > l'app > Achats intégrés > « Non consommable ».
- Code : `lib/premium.dart` (achat, restauration, mémorisation) et `lib/plus_screen.dart` (écran VoxLiso Plus).
- Le paquet boutique (`.aab`) est compilé sans la permission `REQUEST_INSTALL_PACKAGES` : la mise à jour depuis l'application n'existe que dans l'APK GitHub.

### Clé d'envoi Google Play
GitHub Actions produit aussi **`voxliso-play-store`** (fichier `.aab` à envoyer dans la Play Console), signé avec la clé d'envoi, si ces secrets existent (Settings > Secrets and variables > Actions) :

| Secret | Contenu |
|---|---|
| `ANDROID_RELEASE_KEYSTORE_B64` | le fichier `.jks` encodé en base64 |
| `ANDROID_RELEASE_PASSWORD` | le mot de passe de la clé |
| `ANDROID_RELEASE_ALIAS` | `upload` |

Dans la Play Console, laissez Google gérer la clé de signature de l'application (« Signature d'application Play ») : la clé ci-dessus ne sert qu'à envoyer les mises à jour. **Ne publiez jamais le fichier `.jks` ni son mot de passe.**

## Conseils d'utilisation
- **En paysage**, sur un petit support face à la télé : c'est la meilleure position. La télé remplit l'image, les sous-titres sont plus grands et le téléphone ne bouge pas. Activez la rotation automatique de l'écran du téléphone.
- **En portrait**, tenez le téléphone le plus immobile possible.
- La bande jaune est mémorisée séparément pour le portrait et pour le paysage.
- Utilisez le **zoom** pour que les sous-titres occupent une bonne partie de la largeur de l'aperçu.
- Évitez les reflets sur l'écran (lampe, fenêtre).
- Si la voix ne parle pas dans la bonne langue : installez la voix correspondante.
  - Android : *Paramètres > Accessibilité > Synthèse vocale > Moteur Google > Installer les données vocales*.
  - iPhone : *Réglages > Accessibilité > Contenu énoncé > Voix*.

## Limites connues
- Les sous-titres très petits, flous ou sur fond très chargé peuvent être mal lus : rapprochez-vous ou zoomez.
- La voix a un léger décalage (≈1 s) par rapport à l'image : le temps de confirmer la lecture.
- L'écran du téléphone reste allumé pendant la lecture (nécessaire pour que la caméra fonctionne).

---

## Organisation du code
| Fichier | Rôle |
|---|---|
| `lib/main.dart` | Démarrage, thème, orientations autorisées (portrait et paysage) |
| `lib/reader_screen.dart` | Écran principal : caméra, analyse des images, commandes |
| `lib/camera_input.dart` | Conversion des images caméra pour ML Kit (Android NV21 / iOS BGRA) |
| `lib/roi_overlay.dart` | Bande jaune réglable et cadres verts |
| `lib/text_tools.dart` | Nettoyage des sous-titres, comparaison de textes |
| `lib/subtitle_tracker.dart` | Décide quand lire un sous-titre (stabilité, doublons, défilement) |
| `lib/word_learner.dart` | Apprentissage des mots : noms et mots des films, erreurs de lecture, suites de mots ; enregistré dans les réglages |
| `lib/reading_pipeline.dart` | Chaîne de correction d'un sous-titre (ponctuation, erreurs apprises, bouts de phrase, correction) ; utilisée par la lecture et le banc d'essai |
| `lib/ai_stats.dart`, `lib/ai_stats_screen.dart` | Évolution de l'IA : mesures par session et par semaine, écran avec graphique |
| `test/benchmark_test.dart`, `test/bench/`, `tool/bench/report.py` | Banc d'essai de l'IA : dialogues, bruit de caméra, notes, historique et courbe |
| `lib/word_pack.dart` | Format des listes de mots partagées (export, import, fusion de plusieurs téléphones), sans Flutter : réutilisable par un serveur |
| `tool/merge_word_packs.dart` | `dart run tool/merge_word_packs.dart a.json b.json -o commune.json --min 2` : fusionne des listes exportées (mots appris sur au moins 2 téléphones) |
| `lib/word_sync.dart` | Téléchargement quotidien de la liste commune et envoi des mots au relais (si accepté) |
| `lib/language_model.dart` | Base de départ du modèle de langue (suites de mots courantes, `assets/lm/`) |
| `relay/` | Relais des mots (Cloudflare Worker) : reçoit et revérifie les listes, les rend à la tâche de nuit ; `node relay/test.mjs` |
| `shared/` | Liste commune des mots et adresse du relais, lues par les applications |
| `lib/subtitle_style.dart` | Seulement les sous-titres : aspect appris (taille, centre, inclinaison), menus, panneaux et lignes parasites écartés |
| `lib/speech_service.dart` | Synthèse vocale et file d'attente |
| `lib/rate_pacer.dart` | Vitesse automatique : accélération selon le retard de la voix |
| `lib/languages.dart` | Les 22 langues lues (voix, écriture), les autres langues traduites, et les outils d'écriture (`isCjkRune`, `speechWeight`) |
| `lib/language_detector.dart` | Détection automatique de la langue (ML Kit Language ID) |
| `lib/voices.dart` | Liste et classement des voix du téléphone |
| `lib/translator.dart` | Chaîne de traduction (DeepL → Azure → téléphone → ML Kit) et téléchargement des langues |
| `lib/phone_translator.dart` | Traducteur du téléphone : Firefox (Bergamot) sur Android, Apple sur iPhone |
| `lib/bergamot.dart`, `lib/bergamot_models.dart` | Appel de libbergamot (dart:ffi, isolate) ; registre des modèles de Mozilla, téléchargement vérifié |
| `native/bergamot/` | Compilation de Bergamot pour Android arm64 et Linux (scripts de ostpnk/translate-engine, MIT ; moteur mozilla/translations, MPL-2.0) |
| `native/ios/VoxTranslation.swift` | Traduction Apple (cadre Translation, iOS 18+), ajoutée à AppDelegate par `tool/setup.dart` |
| `lib/reading_vote.dart` | Vote mot à mot entre plusieurs lectures d'un même sous-titre |
| `lib/sentence_joiner.dart` | Repérage des phrases coupées entre deux sous-titres et réunion des morceaux avant traduction |
| `lib/history.dart` | Historique des sous-titres lus et son écran |
| `lib/tutorial.dart` | Tutoriel illustré du premier lancement |
| `lib/screen_capture.dart` | Lien avec le service Android de lecture de l'écran du téléphone |
| `native/android/` | Code Kotlin : capture de l'écran (MediaProjection) + OCR ML Kit natif, installé par `tool/setup.dart` |
| `lib/settings.dart`, `lib/settings_sheet.dart` | Réglages enregistrés et écran des réglages |
| `tool/setup.dart` | Configure les dossiers Android/iOS générés (et installe l'icône) |
| `lib/logo.dart` | Logo (bulle-onde) et nom « VoxLiso » dessinés dans l'application |
| `tool/icone/`, `assets/launcher/` | Logo « Bulle-onde » (jaune #FFC93C, bleu nuit #12204A) et images générées pour Android et iOS |
| `test/subtitle_logic_test.dart` | Tests de la logique des sous-titres |

Ajouter une langue à alphabet latin : une ligne dans `lib/languages.dart` (et la retirer de `kOtherLanguages`), plus son dictionnaire `assets/dict/<code>.txt.gz` (FrequencyWords 2018, voir `assets/dict/LICENCE.md`) et son code dans `SpellFixer.languages`.

Bibliothèques : `camera`, `camera_android`, `google_mlkit_text_recognition`, `google_mlkit_language_id`, `google_mlkit_translation`, `flutter_tts`, `wakelock_plus`, `shared_preferences`.
