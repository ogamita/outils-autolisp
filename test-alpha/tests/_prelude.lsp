;;; _prelude.lsp --- Chargé avant toute suite de test-alpha : les sources.
;;; tu:require charge chaque fichier une seule fois par processus.

(tu:require "src/objet.lsp")
(tu:require "src/producteur.lsp")
(tu:require "src/consommateur.lsp")
(tu:require "src/pilote.lsp")
(princ)
