# Banc d'essai de l'IA : erreurs restantes (version 1.1.016)

## Mots encore faux, par type de dégât

Chaque mot abîmé par la caméra (dans au moins une lecture) est rangé selon son dégât ; « aucun dégât » : mot lu juste mais abîmé par la correction.

| Dégât | Mots abîmés | Encore faux, IA coupée | Encore faux, après 10 films | Réparés après 10 films | dont une lecture était juste |
|---|---|---|---|---|---|
| lettres confondues | 147 | 19 | 15 | 89,8 % | 3 |
| accent perdu | 12 | 7 | 7 | 41,7 % | 4 |
| lettre perdue | 21 | 6 | 5 | 76,2 % | 0 |
| lettre en trop | 26 | 2 | 2 | 92,3 % | 0 |
| mot coupé | 13 | 7 | 4 | 69,2 % | 4 |
| mots collés | 40 | 0 | 0 | 100,0 % | 0 |
| aucun dégât | — | 19 | 10 | — | — |
| **total** | 259 | **60** | **43** | | 11 |

Principales sources d'erreurs après 10 films : **lettres confondues** (34,9 %), **aucun dégât** (23,3 %), **accent perdu** (16,3 %).

### Après 10 films, par langue

| Dégât | français | anglais | allemand | espagnol | italien | portugais |
|---|---|---|---|---|---|---|
| lettres confondues | 2 | 4 | 1 | 5 | 3 | 0 |
| accent perdu | 1 | 0 | 2 | 2 | 0 | 2 |
| lettre perdue | 1 | 0 | 1 | 0 | 0 | 3 |
| lettre en trop | 1 | 0 | 0 | 1 | 0 | 0 |
| mot coupé | 1 | 2 | 0 | 0 | 0 | 1 |
| mots collés | 0 | 0 | 0 | 0 | 0 | 0 |
| aucun dégât | 3 | 2 | 1 | 0 | 2 | 2 |

### Exemples (après 10 films)

- **lettres confondues** : fr « se » lu « sc » → dit « sc » ; fr « qu'on » lu « qu'0n » → dit « qu'0n » ; en « i'm » lu « I'rn » → dit « i'm as » ; en « ottoline » lu « OttoIine » → dit « ottoiine » ; en « to » lu « fo » → dit « fo » ; en « be » lu « bc » → dit « bc » ; de « ruhe » lu « Riihe, » → dit « riihe » ; es « no » lu « n0 » → dit « n0 ».
- **accent perdu** : fr « écoute-moi » lu « Ecoute-moi » → dit « ecoute-moi » ; de « spät » lu « spat » → dit « spat » ; de « weiß » lu « weiB » → dit « weib » ; es « elección » lu « eleccion. » → dit « eleccion » ; es « sé » lu « se » → dit « se » ; pt « não » lu « nao » → dit « nao » ; pt « amanhã » lu « amanha. » → dit « amanha ».
- **lettre perdue** : fr « écoute-moi » lu « Écoue-moi » → dit « ecoute-moi » ; de « lass » lu « Las » → dit « las » ; pt « vens » lu « vns » → dit « uns » ; pt « rodrigo » lu « Rodrio, » → dit « rod rio » ; pt « benedita » lu « Beneita, » → dit « beneita ».
- **lettre en trop** : fr « tôt » lu « tôôt » → dit « foot » ; es « por » lu « ¿Poor » → dit « poor ».
- **mot coupé** : fr « n'avais » lu « n'av ais » → dit « n'avais ais » ; en « hiding » lu « hid ing » → dit « hid ing » ; en « listen » lu « Lis ten » → dit « lis listen » ; pt « rodrigo » lu « Ro drigo » → dit « ro rodrigo ».
- **aucun dégât** : fr « le » lu « le » → dit « le ja » ; fr « crois » lu « crois » → dit « crois vrai » ; fr « la » lu « la » → dit « la cu » ; en « think » lu « think » → dit « think row » ; en « again » lu « again » → dit « again to » ; de « ansgar » lu « ansgar » → dit « ans gar » ; it « leandro » lu « leandro » → dit « le andro » ; it « leandro » lu « leandro » → dit « le andro ».
