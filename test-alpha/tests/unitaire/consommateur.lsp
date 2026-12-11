;;; Tests unitaires du module C (consommateur.lsp).

(defsuite "consommateur")
(in-suite "consommateur")

(deftest
  "vide"
  (function
    (lambda (/ c)
      (setq c (consommateur-creer))
      (is-equal 0 (consommateur-champ c "compte") "compte")
      (is-equal 0 (consommateur-champ c "total") "total")
      (is-equal nil (consommateur-champ c "noms") "noms")
      (is-equal 0 (consommateur-champ c "rejets") "rejets"))))

(deftest
  "consommer-objet"
  (function
    (lambda (/ c)
      (setq c (consommateur-consommer (consommateur-creer) (objet-creer 2 "deux" 20)))
      (is-equal 1 (consommateur-champ c "compte") "compte")
      (is-equal 20 (consommateur-champ c "total") "total")
      (is-equal '("deux") (consommateur-champ c "noms") "noms")
      (is-equal 0 (consommateur-champ c "rejets") "rejets"))))

(deftest
  "rejet"
  (function
    (lambda (/ c)
      (setq c (consommateur-consommer-tous
                (consommateur-creer)
                (list "intrus" (objet-creer 1 "un" 10) 42)))
      (is-equal 1 (consommateur-champ c "compte") "un objet accepte")
      (is-equal 10 (consommateur-champ c "total") "total")
      (is-equal 2 (consommateur-champ c "rejets") "deux rejets"))))
