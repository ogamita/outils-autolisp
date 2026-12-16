# AGENTS.md

Consignes globales pour ce dépôt:

- L'encodage des fichiers texte est `UTF-8`.
- Les fins de ligne ne sont pas uniformes: elles dépendent de l'usage du fichier.
- Les scripts et fichiers exécutés sur macOS / Linux utilisent `LF`.
- Les sources AutoLISP, la documentation et les spécifications utilisent `CRLF` par défaut.
- Les textes français doivent être correctement accentués.
- Pour les textes français, utiliser un encodage qui préserve les accents; dans ce dépôt, la règle normale reste `UTF-8`.
- Pour les nouveaux fichiers documentaires, préférer `org-mode`.
- Les fichiers techniques peuvent rester dans leur format usuel, par exemple `README.md`, `AGENTS.md`, `.gitattributes` ou les fichiers de pilotage du dépôt.
- Ne pas convertir rétroactivement un fichier existant d'un format vers un autre uniquement pour appliquer cette convention. Par exemple, ne pas transformer un fichier `*.md` existant en `*.org`.

Règles pratiques:

- `LF` pour les scripts shell, Python, PowerShell, les `Makefile` et les autres fichiers exécutés directement par des outils Unix.
- `CRLF` pour les fichiers `*.lsp`, `*.lisp`, `*.org`, `*.scr` et, sauf exception technique explicite, pour les autres fichiers documentaires.
- À chaque modification de `autolisp-script/autolisp` ou d'une dépendance runtime qu'il charge, incrémenter automatiquement `VERSION_PATCH` dans `autolisp-script/VERSION.TXT`.
- `VERSION` à la racine est la source de vérité de la version de publication. Tous les fichiers `.alpm`, ainsi que `autolisp-introspection/VERSION.TXT`, `autolisp-test/VERSION.TXT` et `*tv:version*` dans `autolisp-validation/src/autolisp-validation.lsp`, doivent porter exactement cette version à chaque commit. Lors de toute modification de `VERSION`, synchroniser les `.alpm` avec `scripts/stamp-alpm-version.sh`, les deux `VERSION.TXT` et `*tv:version*` dans la même modification, puis exécuter `make check-version-coherence`. Un nouveau `.alpm` reprend cette version. Les versions propres aux programmes (`autolisp-script/VERSION.TXT` et `dwg-identifier/src/cli.lisp`) restent indépendantes, comme les références Git régies par `version-rules.md`.
- Dans le code source, les identificateurs peuvent rester sans accent; en revanche, les commentaires et textes français doivent être accentués.
- Pour un nouveau fichier documentaire, choisir `org-mode` par défaut sauf raison technique explicite.
- Pour un fichier existant, on peut ajuster l'encodage et les fins de ligne pour respecter ces conventions, sans changer son format.
- Sur ce poste Windows, GNU Make 4.4.1 est disponible à l'emplacement `C:/Program Files/make-4.4.1-with-guile-w32/bin/make.exe`.

Organisation du dépôt:

- Ce dépôt rassemble plusieurs sous-projets indépendants; il faut les traiter comme des modules séparés, même s'ils partagent le même dépôt Git.
- Chaque sous-projet doit conserver sa propre structure `src/`, `docs/`, `tests/`, etc., et ses propres règles de fonctionnement.
- On peut garder un `Makefile` à la racine de `outils-autolisp` pour quelques cibles générales communes, comme la documentation ou des tests de haut niveau.
- Chaque sous-répertoire de sous-projet doit aussi avoir son propre `Makefile` et ses propres tests indépendants.

Branches et dépôts distants:

- Le dépôt a deux dépôts distants : `origin` (gitlab.com, `ogamita/outils-autolisp`) et `fabrik` (fabrik.sncf.fr, `dmoe-pop/epure/es/outils-autolisp`).
- Chacun des deux porte une branche `master` et une branche `develop`.
- Les branches principales sont `master` sur `origin` et `develop` sur `fabrik`.
- La branche `develop` d'`origin` et la branche `master` de `fabrik` sont conservées comme sauvegardes.
- Garder `master` et `develop` synchronisées sur les deux dépôts distants : après toute intégration sur une branche principale, amener les trois autres branches à la même révision.
