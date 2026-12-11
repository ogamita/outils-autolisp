;;; consommateur.lsp --- Module C : consommateur d'objets O.
;;;
;;; Un consommateur est une liste d'association :
;;;   (("type" . "C") ("compte" . n) ("total" . somme) ("noms" . liste)
;;;    ("rejets" . n))
;;; Il accumule les objets O reçus (compte, somme des valeurs, noms dans
;;; l'ordre d'arrivée) et compte ce qui n'est pas un objet O. Comme le
;;; producteur, il n'est jamais modifié en place.

;| @Global
  Crée un consommateur vide.
  @Returns list: consommateur
|;
(defun consommateur-creer ()
  (list (cons "type" "C")
        (cons "compte" 0)
        (cons "total" 0)
        (cons "noms" nil)
        (cons "rejets" 0)))

;| @Global
  Valeur d'un champ du consommateur.
  @Param conso list: consommateur
  @Param cle string: "compte", "total", "noms" ou "rejets"
  @Returns any: valeur du champ
|;
(defun consommateur-champ (conso cle)
  (cdr (assoc cle conso)))

;| @Global
  Copie du consommateur où un champ prend une nouvelle valeur.
  @Param conso list: consommateur
  @Param cle string: nom du champ
  @Param valeur any: nouvelle valeur
  @Returns list: consommateur modifié
|;
(defun consommateur-changer (conso cle valeur)
  (subst (cons cle valeur) (assoc cle conso) conso))

;| @Global
  Consomme une valeur : un objet O est accumulé, toute autre valeur est
  comptée comme rejet.
  @Param conso list: consommateur
  @Param objet any: valeur reçue
  @Returns list: consommateur mis à jour
|;
(defun consommateur-consommer (conso objet)
  (if (objet-p objet)
    (progn
      (setq conso (consommateur-changer conso "compte"
                                        (1+ (consommateur-champ conso "compte"))))
      (setq conso (consommateur-changer conso "total"
                                        (+ (consommateur-champ conso "total")
                                           (objet-valeur objet))))
      (consommateur-changer conso "noms"
                            (append (consommateur-champ conso "noms")
                                    (list (objet-nom objet)))))
    (consommateur-changer conso "rejets"
                          (1+ (consommateur-champ conso "rejets")))))

;| @Global
  Consomme une liste de valeurs, dans l'ordre.
  @Param conso list: consommateur
  @Param objets list: valeurs reçues
  @Returns list: consommateur mis à jour
|;
(defun consommateur-consommer-tous (conso objets / objet)
  (foreach objet objets
    (setq conso (consommateur-consommer conso objet)))
  conso)

(princ)
