# Créer un niveau

Tous les niveaux sont dans [levels/levels.json](../levels/levels.json), dans l'ordre de jeu. Pas besoin d'ouvrir l'éditeur Godot.

```json
{
  "id": "key",
  "chapter": "IV. Le sac à malices",
  "title": "Clé",
  "par": 16,
  "secret": true,
  "hints": ["La clé est posée près de la porte jaune.", "Ramasse la clé et la planche, puis avance contre la porte grise."],
  "say": {
    "start": "~Tu n'as pas de clé.",
    "pickup": ["Hé ! C'est ma clé !", "Et ma planche aussi !"],
    "locked": ["Verrouillée.", "Vraiment verrouillée."]
  },
  "rooms": {
    "main": [
      "#########",
      "#@..kd..#",
      "#.##X####",
      "#-._...L#",
      "#########"
    ]
  }
}
```

## Légende des cases

| Case | Sens |
|---|---|
| `#` | mur |
| `.` | sol |
| `_` | vide (on tombe, le niveau recommence) |
| `@` | départ (un seul par niveau, toutes pièces confondues) |
| `D` | porte (sortie) |
| `d` | porte peinte : identique à `D`, mais c'est un mur |
| `c` | porte à la craie : devient `D` quand on la touche |
| `L` | porte verrouillée : avancer contre elle avec la clé l'ouvre (elle devient `D`) |
| `-` | planche posée par terre : on la ramasse en marchant dessus. Avancer vers un trou avec la planche la pose dessus (au lieu de tomber) |
| `k` | clé posée par terre : on la ramasse en marchant dessus |
| `s` | interrupteur : marcher dessus fait basculer tous les blocs de la pièce |
| `y` | bloc jaune : debout (un mur) au départ, couché (du sol) après un nombre impair d'interrupteurs |
| `u` | bloc violet : l'inverse du jaune, couché au départ |
| `f` | sol fissuré : il tient une fois, puis s'effondre (devient `_`) dès qu'on le quitte. Derrière, une impasse devient un piège : seul le trou permet de recommencer |
| `X` | faux mur : identique à `#`, mais traversable (fissuré après la révélation) |
| `x` | mur fissuré : identique à `X` après la révélation, mais solide |
| `^ > v <` | escalier : ne se traverse que dans son sens, tourne quand on ne le regarde pas |
| `r` `b` `w` | peinture rouge (inverse), bleue (quart de tour), blanche (normal) |
| `1`–`9` | cabane : relie les deux pièces qui contiennent ce chiffre |
| `i` | glace : on glisse tout droit jusqu'à ce que quelque chose arrête (mur, caisse, case sans glace) |
| `o` | caisse (posée sur du sol) : on la pousse d'une case ; elle glisse sur la glace ; poussée dans un trou, elle le bouche |
| `p` | bouton : appuyé tant que Pico ou une caisse est dessus |
| `g` | grille : ouverte tant que **tous** les boutons de la pièce sont appuyés. On peut toujours sortir d'une grille, même fermée |
| `j` | ressort : marcher dessus fait sauter Pico par-dessus la case suivante (trou, caisse, grille, glace…), deux cases plus loin. Pas par-dessus un mur, une porte ou un bloc debout, ni sur une caisse : alors il reste sur le ressort |
| `N` `E` `S` `W` | tapis roulant vers le haut, la droite, le bas, la gauche : il emporte Pico jusqu'à son bout (on peut monter dessus dans n'importe quel sens). Il ne pousse pas les caisses, et les caisses n'y vont pas |
| `*` | gemme : on la ramasse en marchant dessus (le reflet aussi) |
| `G` | porte au trésor : un mur tant qu'il reste une gemme dans le niveau, puis une sortie. Elle affiche le nombre de gemmes qui manquent |
| `m` | départ du reflet de Pico (une pièce seulement) : à chaque glissement il fait un pas, gauche et droite inversées. Il ne marche que sur le sol simple (sol, boutons, grilles ouvertes, blocs couchés, gemmes, trous bouchés), appuie sur les boutons, ramasse les gemmes, et s'il tombe dans un trou le niveau recommence. Pico et lui ne se traversent pas |
| `q` | potion : marcher dessus rend Pico minuscule, ou grand s'il l'était déjà. Elle reste en place |
| `h` | trou de souris : un mur, sauf pour Pico minuscule. Minuscule, il ne pousse pas les caisses, n'enfonce pas les boutons et ne casse pas le sol fissuré |
| `T` | cachette de la porte timide (2 au minimum, dans une seule pièce). Elle commence à la première dans l'ordre de lecture, les autres sont des murs. Si elle est au bout du regard à la fin d'une action, elle passe à la suivante, dans le sens des aiguilles d'une montre |
| `z` | mouton de poussière (posé sur du sol) : après chaque action, s'il n'est pas regardé, il fait un pas vers Pico (d'abord sur l'axe le plus long). Le toucher fait recommencer. Il marche sur le sol simple, les boutons (il les enfonce), les gemmes (sans les prendre), les grilles ouvertes et les blocs couchés |

## Champs

| Champ | Rôle |
|---|---|
| `id` | identifiant stable (sert aux sauvegardes : ne pas le changer une fois publié) |
| `chapter` | titre de l'acte ; les niveaux consécutifs du même acte sont groupés |
| `title` | nom affiché |
| `rooms` | une ou plusieurs grilles. Lignes de longueurs libres (hors grille = mur). Largeur conseillée ≤ 9 |
| `items` | facultatif : objets déjà dans le sac au départ (`plank`, `key`). Les niveaux de l'histoire n'en ont pas : les objets sont à ramasser dans le niveau |
| `par` | objectif de coups = solution optimale sans faux mur. **Vérifié par les tests** |
| `secret` | `true` si un faux mur permet de faire moins que le par. **Vérifié par les tests** |
| `hints` | au moins 2 indices, du plus vague au plus précis |
| `say` | répliques du narrateur par événement (texte, ou liste jouée dans l'ordre, la dernière se répète) |
| `dark` | `true` : pièce dans le noir |
| `reveals_walls` | `true` : finir ce niveau révèle les faux murs partout |
| `ending` | `true` : la fin de l'histoire est jouée après ce niveau (les chapitres suivants sont la suite) |

**Événements du narrateur :** `start`, `win`, `bump`, `cracked`, `painted_door`, `locked`, `chalk_open`, `fake_wall`, `arrow_blocked`, `fall`, `tint`, `portal`, `drop`, `slide`, `push`, `crate_fill`, `crate_blocked`, `gate_closed`, `gates_open`, `gates_shut`, `pickup` (objet ramassé), `unlock` (porte ouverte avec la clé), `crumble` (le sol fissuré s'effondre), `stuck` (la porte n'est plus atteignable : Filou se moque), `toggle` (interrupteur), `block` (bloc debout), `hop` (ressort), `belt` (tapis), `gem` et `twin_gem` (gemme ramassée par Pico, par le reflet), `treasure_open` (dernière gemme), `treasure_locked` (porte au trésor encore fermée), `twin_bump` (Pico se cogne contre son reflet), `twin_fall` (le reflet tombe), `shrink` et `grow` (potion), `too_small` (minuscule devant une caisse), `too_big` (trop grand pour le trou de souris), `shy` (la porte timide s'enfuit), `creep` (un mouton avance), `sneeze` (un mouton a touché Pico). `drop` : la planche posée sur un trou. Dans une liste, une réplique vide `""` fait taire Filou pour les fois suivantes. Sans réplique définie, Filou dit celles par défaut de [src/game/game.gd](../src/game/game.gd).

**Mensonges :** une réplique qui commence par `~` fait grandir le nez de Filou. Par convention, ce sont ses mensonges… sauf quand on veut tromper le joueur sur la convention (niveaux 18 à 20). Textes courts et simples : le public a 8-9 ans.

## Workflow

1. Dessine la grille, mets `"par": 0`.
2. Lance `godot --headless -s tests/run_tests.gd` : le test échoue en donnant le vrai par, la solution optimale, et s'il existe un secret.
3. Recopie le par (et `"secret": true` si besoin). Si la solution affichée est trop courte ou contourne la mécanique visée, retouche la grille.
