# Obtenir l'accès à la production

Google a répondu « More testing required to access Google Play production ». Ce n'est pas un problème de build : il demande **14 jours de plus de test fermé, avec de vrais testeurs qui jouent**, et la preuve que leurs retours ont servi.

Règles de Google : [exigences de test pour les comptes personnels](https://support.google.com/googleplay/android-developer/answer/14151465?hl=fr).

## Ce qui a sans doute manqué

| Ce que Google regarde | Ce qu'on voit dans le dépôt |
|---|---|
| Des mises à jour pendant le test | Rien entre le 10 novembre et le 19 décembre |
| Des changements venus des testeurs | 1.1.0, 1.1.1 et 1.2.0 ont les mêmes notes de version, et aucune ne cite un retour |
| Des retours recueillis | Aucun n'est noté quelque part |
| Des testeurs actifs | Visible seulement dans la Play Console |

## La règle, et notre marge

- **Obligatoire** : 12 testeurs inscrits **14 jours d'affilée**. Quelqu'un qui quitte le test puis revient repart de zéro.
- **Notre conseil** (Google ne publie pas de seuil) : **15 à 20 inscrits**, qui jouent au moins **4 jours différents**, au moins **6 avis**, et au moins **une mise à jour** qui corrige ce qu'ils ont signalé.
- Les testeurs sont des **adultes avec leur compte Google** (parents, famille, amis, collègues). Les enfants jouent sur leur téléphone, avec leur accord.
- Pas de faux comptes, de robots, ni d'échanges de testeurs qui installent sans jouer : c'est ce que Google cherche à repérer, et le compte développeur est en jeu.

## Le plan

| Jours | Toi | Les testeurs |
|---|---|---|
| Avant | Recruter 15 à 20 personnes, créer un groupe de discussion, donner à chacun un pseudonyme (T01, T02…) | S'inscrire par le lien, installer depuis le Play Store |
| 1 à 3 | Vérifier que tout le monde a installé et joué | Mission 1 |
| 4 à 6 | Trier les retours, corriger les plus fréquents | Mission 2 |
| 7 | Envoyer une version qui corrige, **et le dire dans les notes** | Mettre à jour |
| 8 à 10 | Relancer ceux qui ne jouent plus | Mission 3 |
| 11 | Deuxième version corrigée, si besoin | Mettre à jour |
| 12 à 14 | Recueillir l'avis final | Mission 4 |
| Après 14 jours pleins | Remplir la demande | **Rester inscrits** jusqu'à la réponse |

**Missions** (elles font passer par toutes les parties du jeu) :

1. Niveaux 1 à 6. Ils ouvrent le défi du jour, les rêves, la survie et l'atelier.
2. Niveaux 7 à 15, et un défi du jour. Où as-tu été bloqué ?
3. Rêves sans fin, survie, et changer de costume. Essayer l'ampoule et le bouton annuler.
4. Continuer l'histoire le plus loin possible, dessiner un niveau dans l'atelier, puis donner son avis.

## Messages à envoyer

**Invitation**

> Salut ! J'ai créé un jeu de réflexion pour enfants, *Don't Trust Your Eyes*. Pour le publier, Google me demande de vrais testeurs pendant 14 jours. Il te faut un téléphone Android et 5 à 10 minutes, quatre ou cinq fois en deux semaines, seul ou avec ton enfant.
> 1. Envoie-moi l'adresse Gmail de ton Play Store.
> 2. Ouvre le lien que je t'enverrai, accepte le test, puis installe le jeu depuis le Play Store.
> 3. Très important : ne quitte pas le test et garde le jeu installé jusqu'à mon message.
> Dis-moi franchement ce qui ne va pas, c'est ce qui m'aide le plus !

**Relance**

> Coucou ! Tu as pu rejouer ? La mission du moment : […]. Même « je suis bloqué au niveau 9 » m'aide beaucoup.

**Après une mise à jour**

> Nouvelle version ! Vous m'aviez dit : […]. C'est corrigé. Mettez le jeu à jour dans le Play Store et dites-moi si c'est mieux.

**Avis final**

> 1. Jusqu'à quel niveau es-tu allé ? 2. Où as-tu été bloqué, ou as-tu abandonné ? 3. Quelque chose a-t-il planté, ou semblé bizarre ? 4. Qu'est-ce qui t'a plu (ou à ton enfant) ? 5. Que changerais-tu en premier ? 6. Quel téléphone as-tu ?

Demande aussi aux testeurs d'écrire leur avis sur la page du jeu dans le Play Store (« avis privé au développeur »). Tu les lis dans **Play Console › Surveiller et améliorer › Notes et avis › Commentaires des tests**.

## Le suivi

Dis simplement à l'agent `play-store` ce qui s'est passé : « T03 et T05 ont joué hier, T03 est bloqué au niveau 9 ». Il tient le journal et te dit qui relancer, quoi corriger et quand faire la demande. Ou à la main :

```
node tools/play/campaign.mjs
node tools/play/campaign.mjs ajouter inscrit T01,T02,T03
node tools/play/campaign.mjs ajouter joue T01 "niveaux 1 à 6"
node tools/play/campaign.mjs ajouter retour T01 "bloqué au niveau 9"
node tools/play/campaign.mjs ajouter corrige R1 "indice plus clair au niveau 9" --version 1.3.1
node tools/play/campaign.mjs bilan
```

Le journal (`docs/test-ferme/`) reste sur ton PC, car le dépôt GitHub est public. Garde la liste « T01 = qui » ailleurs, et fais-en une copie. L'outil ne sait que ce que tu notes : compare avec le nombre de testeurs affiché dans la Play Console.

## Avant chaque version : les joueurs simulés

```
node tools/play/simulate.mjs
```

Trois profils (débutant, moyen, à l'aise) jouent les 131 niveaux en quelques secondes. Ils trouvent les impasses que le jeu ne signale pas et les niveaux où l'on abandonne. La validation les lance aussi.

Ils servent à **corriger le jeu**, pas à remplacer les testeurs : Google mesure l'activité de vrais comptes, et la demande ne doit parler que de vraies personnes. Tu peux en revanche écrire, parce que c'est vrai, que chaque version est aussi testée automatiquement.

## La demande

**Play Console › Tableau de bord › Demander l'accès à la production.** Google répond en général en 7 jours ou moins. `campaign.mjs bilan` sort les faits ; les réponses doivent rester vraies et précises.

| Question | Ce qu'il faut raconter |
|---|---|
| Recrutement des testeurs | Qui ils sont et comment tu les as trouvés |
| Activité des testeurs | Combien de jours ils ont joué, quelles parties du jeu, ce qui diffère d'un joueur normal |
| Retours reçus et comment | Le groupe, les avis privés, et les 3 ou 4 remarques les plus fréquentes |
| Public visé | Enfants à partir de 8 ans, avec leurs parents |
| Ce qui rend le jeu unique | Un jeu de réflexion où le narrateur ment : on apprend à observer et à douter. Sans pub, sans achat, sans données |
| Installations la première année | Une estimation modeste et sincère |
| **Changements faits grâce au test** | La réponse la plus importante : « les testeurs ont dit X, la version Y a changé Z » |
| Pourquoi le jeu est prêt | Retours corrigés, plus de plantage signalé, 131 niveaux joués automatiquement à chaque version |

À éviter : « tout le monde a aimé », « aucun problème », ou une liste de nouveautés que personne n'avait demandées.
