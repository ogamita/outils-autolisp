;;; test-tous.lsp --- Fichier de chargement des tests de test-beta.
;;;
;;; Charge toutes les suites par motif. C'est le manifeste du groupe « tous »
;;; (make test-tous, make test) ; les sources sont déjà chargées par
;;; tests/_prelude.lsp.

(tu:load-all "tests/test-unitaire-*.lsp" '(loader tu:load-test))
(tu:load-all "tests/test-integration-*.lsp" '(loader tu:load-test))
(princ)
