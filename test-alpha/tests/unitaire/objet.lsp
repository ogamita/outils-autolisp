;;; Tests unitaires du module O (objet.lsp).

(defsuite "objet")
(in-suite "objet")

(deftest
  "creation"
  (function
    (lambda (/ o)
      (setq o (objet-creer 7 "sept" 70))
      (is-equal 7 (objet-id o) "identifiant")
      (is-equal "sept" (objet-nom o) "nom")
      (is-equal 70 (objet-valeur o) "valeur")
      (is-equal nil (objet-attribut o "absent") "attribut absent"))))

(deftest
  "predicat"
  (function
    (lambda ()
      (is (objet-p (objet-creer 1 "un" 10)) "un objet O")
      (is-not (objet-p nil) "nil")
      (is-not (objet-p '(1 2 3)) "liste de nombres")
      (is-not (objet-p "O") "chaîne")
      (is-not (objet-p (list (cons "type" "P"))) "autre type"))))

(deftest
  "modification"
  (function
    (lambda (/ o o2 o3)
      (setq o (objet-creer 1 "un" 10))
      (setq o2 (objet-modifier o "valeur" 11))
      (setq o3 (objet-modifier o "couleur" "rouge"))
      (is-equal 11 (objet-valeur o2) "attribut existant modifié")
      (is-equal 10 (objet-valeur o) "original inchangé")
      (is-equal "rouge" (objet-attribut o3 "couleur") "attribut ajouté")
      (is-equal 5 (length o3) "ajouté à la fin")
      (is (objet-p o3) "toujours un objet O"))))
