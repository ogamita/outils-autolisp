;;; Tests unitaires du module D (pilote.lsp).
;;; Le bilan est vérifié sur un consommateur écrit à la main, sans P ni C.

(defsuite "pilote")
(in-suite "pilote")

(deftest
  "bilan"
  (function
    (lambda (/ c)
      (setq c (list (cons "type" "C")
                    (cons "compte" 2)
                    (cons "total" 30)
                    (cons "noms" '("a" "b"))
                    (cons "rejets" 1)))
      (is-equal "compte=2 total=30 rejets=1" (pilote-bilan c) "bilan"))))

(deftest
  "aucun-objet"
  (function
    (lambda ()
      (is-equal "compte=0 total=0 rejets=0" (pilote-bilan (pilote-traiter nil))
                "liste vide"))))
