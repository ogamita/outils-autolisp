;;; producteur.lsp --- Module P : producteur d'objets O.
;;;
;;; Un producteur est une liste d'association :
;;;   (("type" . "P") ("prefixe" . <chaîne>) ("suivant" . <entier>))
;;; Il produit des objets O numérotés à partir de « suivant », nommés
;;; « <préfixe>-<id> », de valeur 10 × id. Il n'est jamais modifié en place :
;;; chaque production renvoie le producteur avancé.

;| @Global
  Crée un producteur.
  @Param prefixe string: préfixe des noms produits
  @Param premier int: identifiant du premier objet
  @Returns list: producteur
|;
(defun producteur-creer (prefixe premier)
  (list (cons "type" "P")
        (cons "prefixe" prefixe)
        (cons "suivant" premier)))

;| @Global
  Identifiant du prochain objet produit.
  @Param producteur list: producteur
  @Returns int: identifiant
|;
(defun producteur-suivant (producteur)
  (cdr (assoc "suivant" producteur)))

;| @Global
  Produit un objet O.
  @Param producteur list: producteur
  @Returns list: (objet . producteur avancé)
|;
(defun producteur-produire (producteur / id objet)
  (setq id (producteur-suivant producteur))
  (setq objet (objet-creer id
                           (strcat (cdr (assoc "prefixe" producteur)) "-" (itoa id))
                           (* 10 id)))
  (cons objet
        (subst (cons "suivant" (1+ id)) (assoc "suivant" producteur) producteur)))

;| @Global
  Produit n objets O, dans l'ordre des identifiants.
  @Param producteur list: producteur
  @Param n int: nombre d'objets (0 ou plus)
  @Returns list: (liste des objets . producteur avancé)
|;
(defun producteur-produire-n (producteur n / objets r)
  (setq objets nil)
  (repeat n
    (setq r (producteur-produire producteur))
    (setq objets (cons (car r) objets))
    (setq producteur (cdr r)))
  (cons (reverse objets) producteur))

(princ)
