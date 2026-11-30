;; Contrat exécutable dans une vraie CAO, sans dessin ni fichier métier.
;; Charger après test-runner.lsp, puis appeler tu:verify-fixture-lifecycle.
(defun tu:fixture-setup ()
  (setq *tu:fixture-events* (append *tu:fixture-events* '(setup)))
  (if (= *tu:fixture-mode* "setup-error") (car 42)))

(defun tu:fixture-body ()
  (setq *tu:fixture-events* (append *tu:fixture-events* '(body)))
  (cond
    ((member *tu:fixture-mode* '("assertion" "double-error"))
     (is nil "primary-assertion"))
    ((= *tu:fixture-mode* "runtime-error") (car 42))))

(defun tu:fixture-teardown ()
  (setq *tu:fixture-events* (append *tu:fixture-events* '(teardown)))
  (if (member *tu:fixture-mode* '("teardown-error" "double-error")) (car 42)))

(defun tu:verify-fixture-lifecycle (/ scenario result expected *tu:fixture-mode* *tu:fixture-events*)
  (foreach scenario '(("success" ok (setup body teardown))
                       ("setup-error" error (setup teardown))
                       ("assertion" fail (setup body teardown))
                       ("runtime-error" error (setup body teardown))
                       ("teardown-error" error (setup body teardown))
                       ("double-error" error (setup body teardown)))
    (setq *tu:fixture-mode* (car scenario) *tu:fixture-events* nil)
    (setq result (t:run-test "fixture-contract"
      (list *tu:fixture-mode* 'tu:fixture-body 'tu:fixture-setup 'tu:fixture-teardown)))
    (is-equal (cadr scenario) (car result) *tu:fixture-mode*)
    (is-equal (caddr scenario) *tu:fixture-events* *tu:fixture-mode*)
    (if (= *tu:fixture-mode* "double-error")
      (progn
        (is (wcmatch (cadddr result) "*primary-assertion*") "Diagnostic initial perdu")
        (is (wcmatch (cadddr result) "*teardown:*") "Diagnostic teardown perdu"))))
  T)
(princ "")
