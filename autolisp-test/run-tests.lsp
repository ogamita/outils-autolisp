;; run-tests.lsp -- Point d'entrée Lisp du pilote autolisp-test-run.sh.
;;
;; Le pilote scripts/autolisp-test-run.sh, appelé par les cibles de
;; autolisp-test.mk, lance le moteur ainsi :
;;
;;   -x (setq *tu:repo-dir* ... *outils-autolisp-root* ... ...)
;;   -l autolisp-test/run-tests.lsp      ; ce fichier : charge le harnais
;;   -l <workdir>/selection.lsp          ; (tu:run-selection '(...))
;;   -x (C:MAIN)
;;
;; Toutes les variables sont fournies par le pilote : ce fichier ne cherche
;; ni le projet ni outils-autolisp (pas de findfile).
;;
;; Le LOAD du harnais reste au premier niveau : alfe ne normalise que les
;; fichiers chargés par un LOAD de premier niveau.

(vl-load-com)

(if (not (and (boundp '*outils-autolisp-root*) *outils-autolisp-root*))
  (progn
    (prompt "\n[tu] Error: run-tests.lsp needs *outils-autolisp-root* (set by autolisp-test-run.sh).")
    (exit)))

(load (strcat *outils-autolisp-root* "/autolisp-test/test-runner.lsp"))

(princ "")
