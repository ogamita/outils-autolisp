;;; test-tous.lsp --- Fichier de chargement des tests de test-gamma.
;;;
;;; Les fichiers de tests sont rangés à côté des sources ; chacun est chargé
;;; explicitement. C'est le manifeste du groupe « tous » (make test-tous,
;;; make test) ; les sources sont déjà chargées par tests/_prelude.lsp.

(tu:load-test "src/test-objet.lsp")
(tu:load-test "src/test-producteur.lsp")
(tu:load-test "src/test-consommateur.lsp")
(tu:load-test "src/test-pilote.lsp")
(tu:load-test "src/test-integration.lsp")
(princ)
