;;; check-load.lsp --- Vérifie que la DLL est chargée et répond (ch--version).
(defun C:CHECK-LOAD (/ ch-v)
  (setq ch-v (vl-catch-all-apply 'ch--version nil))
  (if (or (vl-catch-all-error-p ch-v) (/= (car ch-v) 1))
    (progn (princ "\nCHECK-LOAD: ECHEC\n") (t:set-status 1))
    (progn (princ (strcat "\nCHECK-LOAD: OK " (cadr ch-v) "\n")) (t:set-status 0)))
  (princ))
