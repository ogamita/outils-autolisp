;;; Tests unitaires du module P (producteur.lsp).

(defsuite "producteur")
(in-suite "producteur")

(deftest
  "creation"
  (function
    (lambda (/ p)
      (setq p (producteur-creer "lot" 5))
      (is-equal 5 (producteur-suivant p) "premier identifiant"))))

(deftest
  "produire-un"
  (function
    (lambda (/ r o)
      (setq r (producteur-produire (producteur-creer "lot" 3)))
      (setq o (car r))
      (is (objet-p o) "produit un objet O")
      (is-equal 3 (objet-id o) "identifiant")
      (is-equal "lot-3" (objet-nom o) "nom")
      (is-equal 30 (objet-valeur o) "valeur")
      (is-equal 4 (producteur-suivant (cdr r)) "producteur avancé"))))

(deftest
  "produire-plusieurs"
  (function
    (lambda (/ r o ids)
      (setq r (producteur-produire-n (producteur-creer "x" 1) 3))
      (setq ids nil)
      (foreach o (car r)
        (setq ids (cons (objet-id o) ids)))
      (is-equal '(1 2 3) (reverse ids) "identifiants dans l'ordre")
      (is-equal 4 (producteur-suivant (cdr r)) "producteur avancé de 3")
      (is-equal nil (car (producteur-produire-n (producteur-creer "x" 1) 0))
                "zéro objet"))))
