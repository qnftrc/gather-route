# Story map de HerbRoute

Lecture : de gauche à droite, le parcours d'un joueur qui récolte ; de haut en bas, du plus essentiel au plus accessoire. Références F = [FONCTIONNALITES.md](FONCTIONNALITES.md), D = décisions et B = besoins du [JOURNAL.md](JOURNAL.md) et de [BESOINS.md](BESOINS.md). Légende : ✅ validé en jeu · 🟦 livré, testé hors jeu seulement · 💡 idée · ⛔ hors périmètre · ✖ annulé.

## Colonne vertébrale (activités du joueur)
| 1. Choisir sa récolte | 2. Générer la route | 3. Suivre la route | 4. Voir la route | 5. Vérifier les points | 6. Ajuster en route | 7. Entretenir les données |
|---|---|---|---|---|---|---|

## Détail par activité et par tranche

### 1. Choisir sa récolte
| Tranche | Histoires |
|---|---|
| **Essentiel** | 🟦 Région détectée à ma position (F3) · 🟦 Région vers carte TomTom, surcharge `/hr setmap` (F2) · 🟦 Choix des herbes d'une région avec le nombre de points (F10) |
| **Confort** | 🟦 Menu View : par région, par objet (plusieurs objets, régions classées par points, F74) ou par valeur (prix d'Auctionator, zones classées par valeur, F75) · 🟦 Noms de régions et de minerais pour un client français (F73) · 🟦 Recherche de région par lettres dans la liste (F70) · 🟦 Choix herbes ou minerais, puis région, puis type (F16) · 🟦 Départ X/Y modifiable et « My position » (F10) · 🟦 Réglages mémorisés (F13) · 🟦 Commandes `/hr herbe`, `/hr ores …`, `/hr région: herbe` (F9) |
| **Plus tard** | ⛔ Routes multi-régions (F40) · ⛔ Texte de l'add-on en français (F41) |

### 2. Générer la route
| Tranche | Histoires |
|---|---|
| **Essentiel** | 🟦 Route optimisée, plus proche voisin puis 2-opt, identique au planner (F4) · 🟦 Génération sans gel du client (F5) · 🟦 Base de points d'herbes embarquée (F1) |
| **Confort** | 🟦 Fusion des points voisins à 1 unité, `/hr merge` (F54) · 🟦 Points d'herbes GatherMate ajoutés (F15) |
| **Plus tard** | ✖ Route qui tient compte du relief (B13, annulé) |

### 3. Suivre la route
| Tranche | Histoires |
|---|---|
| **Essentiel** | 🟦 Mode Suivi : un waypoint à la fois, arrivée automatique (F6) · 🟦 Skip, Stop, retrait externe (F8) |
| **Confort** | 🟦 Touches clavier et bouton Skip à l'écran (F53) · 🟦 Case pour couper les messages de l'add-on dans le chat, `/hr chat` (F69) · 🟦 Bouton Options, cases masquées par défaut, messages du chat désactivés par défaut (F76) · 🟦 Distance d'arrivée réglable (F10) · 🟦 Fenêtre de stats : durée, butin des cueillettes et des bêtes, estimation en or avec les prix d'Auctionator mémorisés, `/hr stats` (F72) · 🟦 Fenêtre Sessions : routes de 10 minutes ou plus gardées 7 jours, vues List et Average (nombre de sessions, durée moyenne, or par heure), `/hr sessions` (F78) · 🟦 Cadre Yes / No au Stop manuel et au Reset (F79) · 🟦 Boutons Sessions et Stats dans la barre de titre (F80) · 🟦 Clic sur une session : ses stats figées (F81) · 🟦 Route mixte herbes + minerais avec coût de bascule réglable (F82) · 🟦 Alerte de changement de pistage cliquable ou automatique (F83) · 🟦 Stats d'une route mixte séparées en Herbs et Ores (F84) |

### 4. Voir la route
| Tranche | Histoires |
|---|---|
| **Essentiel** | ✅ Tracé sur la carte du monde (F11) : validé en jeu après correctif · 🟦 Tracé sur la minimap, tous les points restants (F12) |
| **Confort** | 🟦 Overlay désactivé en mode manette · ✅ Diagnostic `/hr map` du tracé de la carte |

### 5. Vérifier les points avec la minimap
| Tranche | Histoires |
|---|---|
| **Essentiel** | ✅ Lecture d'un point jaune par la minimap, présence = au moins une ligne d'infobulle (F34, F36, F38) · ✅ Calibration de la méthode de sondage, herbes et minerais (F47) · 🟦 Vérification du point courant, modes `report` et `remove` (F39, F22–F24) |
| **Confort** | 🟦 Vérification en avance sur toute la route (F49) · 🟦 Sondage du plus proche au plus éloigné (F62) · 🟦 Retrait des minerais, même méthode (F52) · 🟦 Pistage isolé pendant la route, rétabli à l'arrêt (F21) · ✅ Projection des points sur la minimap vérifiée : 3 unités d'écart, échelle 1,01 (F46) · ✅ Zone de réponse d'un blip mesurée : environ 22 unités, centrée sur le point (`/hr probe zone`, F65) · 🟦 Recontrôle d'un point confirmé à 110 yd (F66) · 🟦 Sondes en combat par une case, toutes les sondes (F67) |
| **Plus tard** | 💡 Dézoom temporaire pendant la passe (F31) |

### 6. Ajuster en route
| Tranche | Histoires |
|---|---|
| **Confort** | 🟦 Réordonnancement des points restants depuis ma position, option `/hr reroute` (F55) · 🟦 Surveillance des points de la base hors route (atteints, skippés, retirés) qui réapparaissent dans ma minimap : sondage caché à chaque 60 yd parcourus, réinsertion et route recalculée, `/hr revive` (F60) · 🟦 Cueillette : vague de ressondage au début, pendant la canalisation, `/hr gather` (F68) · 🟦 Cible = point rempli le plus proche après une sonde, route recalculée à l'arrivée, `/hr nearest` (F61) · 🟦 Faux positifs : un ambigu est traité comme un point rempli ordinaire, sondage décalé en arrière-plan, rejeté traité comme absent, `/hr ambiguity` (F63) · 🟦 Croix rouges sur les spots ambigus en attente ou non résolus (F71) · 🟦 Un point qui répond est réinséré en tête de route, la règle du plus proche s'applique (F60, F61) |
| **Plus tard** | 💡 `/hr restore` : remettre la route d'origine (F25) · 💡 Mémoire de récolte (F32) · 💡 Recalcul complet (F33, remplacé en partie par F55) · ✖ Mémoire des points visités, nouveaux nœuds par balayage, validation par le butin (F56 à F58, annulés) · ✖ Zoom d'arbitrage de 0 à 5 (F64, annulé) |

### 7. Entretenir les données
| Tranche | Histoires |
|---|---|
| **Essentiel** | 🟦 Base d'origine jamais modifiée, ajouts seulement (D8, D17) · 🟦 Minerais GatherMate, 8 920 points (F59) |
| **Confort** | 🟦 Minerais Wowhead par export du navigateur, 520 points ajoutés (F51) · 🟦 Données de zone Wowhead : Mount Hyjal, +430 points (F77) · 🟦 Outils de fusion, de comparaison et de doublons (`tools/`, `docs/COMPARAISON_BASES.md`, `docs/DOUBLONS.md`) |
| **Plus tard** | ⛔ Recalage de la base d'après les écarts mesurés (F43) |

### 8. Diagnostiquer
Archivée : voir [archives/STORY_MAP_DIAGNOSTIC.md](archives/STORY_MAP_DIAGNOSTIC.md).

## Tranches de livraison
| Tranche | Contenu |
|---|---|
| **Validé en jeu** | Lecture et sondage par la minimap (F34, F36, F38), calibration herbes et minerais (F47), projection des points (F46), `/hr probe` (F20), diagnostic `/hr map`, tracé de la carte du monde (F11) |
| **Livré, à tester en jeu** | Génération et suivi de route (F1 à F6, F8), fenêtre (F10), touches et bouton Skip (F53), tracé de la minimap (F12), vérification du point courant et en avance (F39, F49), retrait des minerais (F52), isolement du pistage (F21), `/hr reroute` (F55), `/hr revive` (F60), `/hr nearest` (F61), sondage par proximité (F62), positifs ambigus (F63), recontrôle à 110 yd (F66), sondes en combat (F67), cueillette (F68), messages (F69), recherche de région (F70), croix rouges (F71), fenêtre de stats (F72), client français (F73), vue Item (F74), menu View et vue Value (F75), bouton Options (F76), données de Mount Hyjal (F77), fenêtre Sessions (F78), cadre Yes / No (F79), boutons de la barre de titre (F80), clic sur une session (F81), route mixte (F82), alerte de changement de pistage (F83), stats Herbs / Ores d'une route mixte (F84), `/hr merge` (F54), bases de minerais (F16, F51) |
| **Idées** | F25, F29, F31, F32, F33, F44 |
| **Hors périmètre ou annulé** | F40, F41, F42, F43 · relief (B13) · F56, F57, F58 · F64 |

## Écarts connus entre la carte et les fichiers
Quelques lignes de `FONCTIONNALITES.md` sont périmées (F26 : sécurité sur la projection supprimée par D20 ; F46 : premier essai invalide, remplacé par les scans valides). Cette story map reflète l'état réel.
