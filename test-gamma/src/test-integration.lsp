;;; Test d'intégration du flux D -> {P, C} -> O : le pilote fait produire des
;;; objets O par le producteur et les fait consommer par le consommateur.

(defsuite "integration")
(in-suite "integration")

(deftest
  "flux-complet"
  (function
    (lambda (/ c)
      (setq c (pilote-executer "lot" 3))
      (is-equal 3 (consommateur-champ c "compte") "trois objets consommes")
      (is-equal 60 (consommateur-champ c "total") "10 + 20 + 30")
      (is-equal '("lot-1" "lot-2" "lot-3") (consommateur-champ c "noms")
                "noms dans l'ordre de production")
      (is-equal 0 (consommateur-champ c "rejets") "aucun rejet"))))

(deftest
  "flux-avec-intrus"
  (function
    (lambda (/ objets c)
      (setq objets (car (producteur-produire-n (producteur-creer "lot" 1) 2)))
      (setq c (pilote-traiter (append objets (list "intrus"))))
      (is-equal "compte=2 total=30 rejets=1" (pilote-bilan c) "bilan"))))

(deftest
  "bilan-flux"
  (function
    (lambda ()
      (is-equal "compte=4 total=100 rejets=0" (pilote-bilan (pilote-executer "z" 4))
                "quatre objets"))))
