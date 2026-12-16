;;; fabriquer-dessin.lsp --- Dessin de test des poignées (blocs-attributs.dxf)
;;;
;;; Construit, dans le dessin courant, les entités que vérifient les tests
;;; de poignées et de résolution d'objets :
;;;
;;;   - bloc TVB (base 0,0) : un cercle, un ATTDEF NOM (justifié à gauche)
;;;     et un ATTDEF UUID (centré) ;
;;;   - INSERT 1 (calque L1) : TVB en 10,20, échelle 1, rotation 0,
;;;     attributs NOM = "A1" et UUID = "uuid-attribut-1" ;
;;;   - INSERT 2 (calque L1) : TVB en 100,50, échelle 2, rotation 90°,
;;;     attributs NOM = "Aé2" et UUID = "uuid-attribut-2" ;
;;;   - LINE (calque L2) de 0,-10 à 10,-10, avec xdata SCHMSPLUS portant
;;;     (1000 . "UUID") (1000 . "uuid-xdata-ligne"), précédés d'un UUID
;;;     imbriqué (1002 "{" ... "}") qui ne doit pas être pris ;
;;;   - LINE (calque L2) de 0,-30 à 10,-30.
;;;
;;; Utilisé par les tests (dessin courant de clautolisp) et par
;;; « make fixtures », qui enregistre le résultat en DXF.

(defun tvt-fabriquer-dessin ()
  (regapp "SCHMSPLUS")
  (entmake '((0 . "BLOCK") (2 . "TVB") (70 . 2) (10 0.0 0.0 0.0)))
  (entmake '((0 . "CIRCLE") (8 . "0") (10 0.0 0.0 0.0) (40 . 1.0)))
  (entmake '((0 . "ATTDEF") (8 . "0") (10 1.0 1.0 0.0) (40 . 0.5)
             (1 . "?") (3 . "Nom") (2 . "NOM") (70 . 0)))
  (entmake '((0 . "ATTDEF") (8 . "0") (10 0.0 -2.0 0.0) (11 0.0 -2.0 0.0) (40 . 0.5)
             (1 . "?") (3 . "Uuid") (2 . "UUID") (70 . 0) (72 . 1)))
  (entmake '((0 . "ENDBLK")))
  ;; INSERT 1 : identité + translation.
  (entmake '((0 . "INSERT") (8 . "L1") (2 . "TVB") (66 . 1) (10 10.0 20.0 0.0)
             (41 . 1.0) (42 . 1.0) (43 . 1.0) (50 . 0.0)))
  (entmake '((0 . "ATTRIB") (8 . "L1") (10 11.0 21.0 0.0) (40 . 0.5)
             (1 . "A1") (2 . "NOM") (70 . 0) (72 . 0) (74 . 0)))
  (entmake '((0 . "ATTRIB") (8 . "L1") (10 9.0 18.0 0.0) (11 10.0 18.0 0.0) (40 . 0.5)
             (1 . "uuid-attribut-1") (2 . "UUID") (70 . 0) (72 . 1) (74 . 0)))
  (entmake '((0 . "SEQEND")))
  ;; INSERT 2 : échelle 2, rotation 90°.
  (entmake (list '(0 . "INSERT") '(8 . "L1") '(2 . "TVB") '(66 . 1) '(10 100.0 50.0 0.0)
                 '(41 . 2.0) '(42 . 2.0) '(43 . 2.0) (cons 50 (/ pi 2.0))))
  (entmake (list '(0 . "ATTRIB") '(8 . "L1") '(10 98.0 52.0 0.0) '(40 . 1.0)
                 '(1 . "Aé2") '(2 . "NOM") '(70 . 0) '(72 . 0) '(74 . 0) (cons 50 (/ pi 2.0))))
  (entmake (list '(0 . "ATTRIB") '(8 . "L1") '(10 104.0 50.0 0.0) '(11 104.0 50.0 0.0) '(40 . 1.0)
                 '(1 . "uuid-attribut-2") '(2 . "UUID") '(70 . 0) '(72 . 1) '(74 . 0)
                 (cons 50 (/ pi 2.0))))
  (entmake '((0 . "SEQEND")))
  ;; Lignes du calque L2.
  (entmake '((0 . "LINE") (8 . "L2") (10 0.0 -10.0 0.0) (11 10.0 -10.0 0.0)
             (-3 ("SCHMSPLUS"
                  (1000 . "/es/schms/classe") (1070 . 1)
                  (1000 . "POSTE") (1002 . "{") (1000 . "UUID") (1000 . "uuid-imbrique") (1002 . "}")
                  (1000 . "UUID") (1000 . "uuid-xdata-ligne")))))
  (entmake '((0 . "LINE") (8 . "L2") (10 0.0 -30.0 0.0) (11 10.0 -30.0 0.0)))
  (princ))
