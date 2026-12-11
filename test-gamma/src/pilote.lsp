;;; pilote.lsp --- Module D : pilote du flux D -> {P, C} -> O.
;;;
;;; Le pilote crée un producteur P, lui fait produire des objets O, les
;;; transmet à un consommateur C et rend le bilan de ce dernier.

;| @Global
  Transmet des valeurs à un consommateur neuf.
  @Param objets list: valeurs à consommer (objets O ou non)
  @Returns list: consommateur après consommation
|;
(defun pilote-traiter (objets)
  (consommateur-consommer-tous (consommateur-creer) objets))

;| @Global
  Exécute le flux complet : n objets produits avec le préfixe donné, à partir
  de l'identifiant 1, puis consommés.
  @Param prefixe string: préfixe des noms
  @Param n int: nombre d'objets
  @Returns list: consommateur après consommation
|;
(defun pilote-executer (prefixe n / r)
  (setq r (producteur-produire-n (producteur-creer prefixe 1) n))
  (pilote-traiter (car r)))

;| @Global
  Bilan lisible d'un consommateur.
  @Param conso list: consommateur
  @Returns string: "compte=<n> total=<somme> rejets=<n>"
|;
(defun pilote-bilan (conso)
  (strcat "compte=" (itoa (consommateur-champ conso "compte"))
          " total=" (itoa (consommateur-champ conso "total"))
          " rejets=" (itoa (consommateur-champ conso "rejets"))))

(princ)
