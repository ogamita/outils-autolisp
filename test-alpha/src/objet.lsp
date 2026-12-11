;;; objet.lsp --- Module O : objet à attributs.
;;;
;;; Un objet O est une liste d'association dont les clés sont des chaînes ;
;;; la première paire porte le type :
;;;   (("type" . "O") ("id" . <entier>) ("nom" . <chaîne>) ("valeur" . <nombre>))
;;; Les attributs supplémentaires s'ajoutent à la fin (objet-modifier).

;| @Global
  Crée un objet O.
  @Param id int: identifiant
  @Param nom string: nom
  @Param valeur number: valeur
  @Returns list: objet O
|;
(defun objet-creer (id nom valeur)
  (list (cons "type" "O")
        (cons "id" id)
        (cons "nom" nom)
        (cons "valeur" valeur)))

;| @Global
  Indique si une valeur est un objet O.
  @Param x any: valeur quelconque
  @Returns T | nil: T pour un objet O
|;
(defun objet-p (x)
  (and (vl-consp x)
       (vl-consp (car x))
       (equal (car x) (cons "type" "O"))))

;| @Global
  Valeur d'un attribut.
  @Param objet list: objet O
  @Param cle string: nom de l'attribut
  @Returns any: valeur, ou nil si l'attribut est absent
|;
(defun objet-attribut (objet cle)
  (cdr (assoc cle objet)))

;| @Global
  Identifiant d'un objet.
  @Param objet list: objet O
  @Returns int: identifiant
|;
(defun objet-id (objet)
  (objet-attribut objet "id"))

;| @Global
  Nom d'un objet.
  @Param objet list: objet O
  @Returns string: nom
|;
(defun objet-nom (objet)
  (objet-attribut objet "nom"))

;| @Global
  Valeur d'un objet.
  @Param objet list: objet O
  @Returns number: valeur
|;
(defun objet-valeur (objet)
  (objet-attribut objet "valeur"))

;| @Global
  Copie d'un objet où un attribut prend une nouvelle valeur ; un attribut
  absent est ajouté à la fin.
  @Param objet list: objet O
  @Param cle string: nom de l'attribut
  @Param valeur any: nouvelle valeur
  @Returns list: objet modifié (l'original est inchangé)
|;
(defun objet-modifier (objet cle valeur / ancien)
  (setq ancien (assoc cle objet))
  (if ancien
    (subst (cons cle valeur) ancien objet)
    (append objet (list (cons cle valeur)))))

(princ)
