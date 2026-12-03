# Banc d'essai de l'IA : erreurs restantes (version 1.1.018)

## Mots encore faux, par type de dégât

Chaque mot abîmé par la caméra (dans au moins une lecture) est rangé selon son dégât ; « aucun dégât » : mot lu juste mais abîmé par la correction.

| Dégât | Mots abîmés | Encore faux, IA coupée | Encore faux, après 10 films | Réparés après 10 films | dont une lecture était juste |
|---|---|---|---|---|---|
| lettres confondues | 147 | 7 | 4 | 97,3 % | 2 |
| accent perdu | 12 | 2 | 2 | 83,3 % | 1 |
| lettre perdue | 21 | 6 | 5 | 76,2 % | 0 |
| lettre en trop | 26 | 2 | 2 | 92,3 % | 0 |
| mot coupé | 13 | 7 | 4 | 69,2 % | 4 |
| mots collés | 40 | 0 | 0 | 100,0 % | 0 |
| aucun dégât | — | 12 | 7 | — | — |
| **total** | 259 | **36** | **24** | | 7 |

Principales sources d'erreurs après 10 films : **aucun dégât** (29,2 %), **lettre perdue** (20,8 %), **lettres confondues** (16,7 %).

### Après 10 films, par langue

| Dégât | français | anglais | allemand | espagnol | italien | portugais |
|---|---|---|---|---|---|---|
| lettres confondues | 0 | 1 | 0 | 2 | 1 | 0 |
| accent perdu | 1 | 0 | 0 | 1 | 0 | 0 |
| lettre perdue | 1 | 0 | 1 | 0 | 0 | 3 |
| lettre en trop | 1 | 0 | 0 | 1 | 0 | 0 |
| mot coupé | 1 | 2 | 0 | 0 | 0 | 1 |
| mots collés | 0 | 0 | 0 | 0 | 0 | 0 |
| aucun dégât | 3 | 2 | 0 | 0 | 0 | 2 |

### Exemples (après 10 films)

- **lettres confondues** : en « i'm » lu « I'rn » → dit « i'm as » ; es « la » lu « Ia » → dit « ia » ; es « última » lu « últirna » → dit « ultima » ; it « leandro » lu « Lcandro? » → dit « lcandro ».
- **accent perdu** : fr « écoute-moi » lu « Ecoute-moi » → dit « ecoute-moi » ; es « sé » lu « se » → dit « se ».
- **lettre perdue** : fr « écoute-moi » lu « Écoue-moi » → dit « ecoute-moi » ; de « lass » lu « Las » → dit « las » ; pt « vens » lu « vns » → dit « uns » ; pt « rodrigo » lu « Rodrio, » → dit « rodrio » ; pt « benedita » lu « Beneita, » → dit « beneita ».
- **lettre en trop** : fr « tôt » lu « tôôt » → dit « foot » ; es « por » lu « ¿Poor » → dit « poor ».
- **mot coupé** : fr « n'avais » lu « n'av ais » → dit « n'avais ais » ; en « hiding » lu « hid ing » → dit « hid ing » ; en « listen » lu « Lis ten » → dit « lis listen » ; pt « rodrigo » lu « Ro drigo » → dit « ro rodrigo ».
- **aucun dégât** : fr « le » lu « le » → dit « le ja » ; fr « crois » lu « crois » → dit « crois vrai » ; fr « la » lu « la » → dit « la cu » ; en « think » lu « think » → dit « think row » ; en « again » lu « again » → dit « again to » ; pt « encontramo-nos » lu « encontramo-nos » → dit « encontramos-nos » ; pt « vamos » lu « vamos » → dit « vamos che ».
