;;; run-tests.lsp --- Point d'entrée des tests csharp-hash-table.

(defun C:MAIN (/ ch-summary)
  (setq ch-summary (run-suite "csharp-hash-table"))
  (if (and ch-summary
           (= (car ch-summary) :suite)
           (= (cadr (member :fail ch-summary)) 0)
           (= (cadr (member :error ch-summary)) 0))
    (t:set-status 0)
    (t:set-status 1))
  (princ ""))
