;;; run-tests.lsp --- Point d'entrée des tests autolisp-validation.
;;;
;;; TVT_SUITE (variable d'environnement) choisit la suite :
;;; autolisp-validation par défaut, autolisp-validation-dxf pour les tests
;;; sur le DXF enregistré (lancés par « make test-dxf-clautolisp »).

(defun C:MAIN (/ tvt-suite)
  (setq tvt-suite (getenv "TVT_SUITE"))
  (if (or (null tvt-suite) (= tvt-suite ""))
    (setq tvt-suite "autolisp-validation"))
  (setq *t:last-fail* 0
        *t:last-error* 0
        *t:last-total* 0)
  (run-suite tvt-suite)
  (if (and (> *t:last-total* 0)
           (= *t:last-fail* 0)
           (= *t:last-error* 0))
    (t:set-status 0)
    (t:set-status 1))
  (princ ""))
