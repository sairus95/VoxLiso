# Banc d'essai de l'IA : erreurs restantes (version 1.1.020)

## Mots encore faux, par type de dégât

Chaque mot abîmé par la caméra (dans au moins une lecture) est rangé selon son dégât ; « aucun dégât » : mot lu juste mais abîmé par la correction.

| Dégât | Mots abîmés | Encore faux, IA coupée | Encore faux, après 10 films | Réparés après 10 films | dont une lecture était juste |
|---|---|---|---|---|---|
| lettres confondues | 147 | 7 | 3 | 98,0 % | 1 |
| accent perdu | 12 | 2 | 2 | 83,3 % | 1 |
| lettre perdue | 21 | 6 | 5 | 76,2 % | 0 |
| lettre en trop | 26 | 2 | 2 | 92,3 % | 0 |
| mot coupé | 13 | 0 | 0 | 100,0 % | 0 |
| mots collés | 40 | 0 | 0 | 100,0 % | 0 |
| aucun dégât | — | 7 | 1 | — | — |
| **total** | 259 | **24** | **13** | | 2 |

Principales sources d'erreurs après 10 films : **lettre perdue** (38,5 %), **lettres confondues** (23,1 %), **accent perdu** (15,4 %).

### Après 10 films, par langue

| Dégât | français | anglais | allemand | espagnol | italien | portugais |
|---|---|---|---|---|---|---|
| lettres confondues | 0 | 0 | 0 | 2 | 1 | 0 |
| accent perdu | 1 | 0 | 0 | 1 | 0 | 0 |
| lettre perdue | 1 | 0 | 1 | 0 | 0 | 3 |
| lettre en trop | 1 | 0 | 0 | 1 | 0 | 0 |
| mot coupé | 0 | 0 | 0 | 0 | 0 | 0 |
| mots collés | 0 | 0 | 0 | 0 | 0 | 0 |
| aucun dégât | 0 | 0 | 0 | 0 | 0 | 1 |

### Exemples (après 10 films)

- **lettres confondues** : es « la » lu « Ia » → dit « ia » ; es « última » lu « últirna » → dit « ultima » ; it « leandro » lu « Lcandro? » → dit « lcandro ».
- **accent perdu** : fr « écoute-moi » lu « Ecoute-moi » → dit « ecoute-moi » ; es « sé » lu « se » → dit « se ».
- **lettre perdue** : fr « écoute-moi » lu « Écoue-moi » → dit « ecoute-moi » ; de « lass » lu « Las » → dit « las » ; pt « vens » lu « vns » → dit « uns » ; pt « rodrigo » lu « Rodrio, » → dit « rodrio » ; pt « benedita » lu « Beneita, » → dit « beneita ».
- **lettre en trop** : fr « tôt » lu « tôôt » → dit « foot » ; es « por » lu « ¿Poor » → dit « poor ».
- **aucun dégât** : pt « encontramo-nos » lu « encontramo-nos » → dit « encontramos-nos ».
