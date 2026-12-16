;;; load-dll.lsp --- Charge la DLL désignée par la variable d'environnement CH_DLL.
;;; (Positionnée par les cibles test-bricscad / test-autocad du Makefile.)
(if (getenv "CH_DLL")
  (progn
    (command "_.NETLOAD" (getenv "CH_DLL"))
    (princ (strcat "\nDLL: " (getenv "CH_DLL") "\n"))))
(princ)
