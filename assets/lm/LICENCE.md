# Suites de mots courantes (modèle de langue de départ)

Les fichiers `fr`, `en`, `de`, `es` et `it` (`.txt.gz`) sont adaptés des listes
**Google Books n-gram frequency** d'orgtre
(https://github.com/orgtre/google-books-ngram-frequency), établies à partir du
**Google Books Ngram Corpus** (version 3, 2020-02-17). Pour l'anglais : la liste
« English Fiction ».

Contenu sous licence **Creative Commons Attribution 3.0 Unported (CC BY 3.0)** :
https://creativecommons.org/licenses/by/3.0/

Modifications : suites de 2 à 5 mots découpées en suites de 2 et 3 mots,
apostrophes recollées (« d' un » → « d'un »), mots en minuscules, suites
contenant autre chose que des mots retirées, fréquences additionnées puis
remplacées par une force de 1 à 3 (10 % les plus fréquentes : 3 ; 30 % suivantes : 2 ;
autres : 1). Fabriqué par `tool/lm/build_base_lm.py`.
