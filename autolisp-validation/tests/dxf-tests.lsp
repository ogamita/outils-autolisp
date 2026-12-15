;;; dxf-tests.lsp --- Poignées et résolution sur le DXF enregistré
;;;
;;; Lancés sur le dessin tests/.travail/dxf/blocs-attributs.dxf écrit par
;;; le test « tv:enregistrer-dxf » de validation-tests.lsp (dessin de
;;; tests/donnees/fabriquer-dessin.lsp), rouvert par clautolisp --dwg.

(defsuite "autolisp-validation-dxf")
(in-suite "autolisp-validation-dxf")

(defun tvtd-handle (valeur-nom / trouve d)
  (foreach d (tv:objets-par-bloc nil "TVB" "NOM" valeur-nom)
    (if (null trouve) (setq trouve (tv--valeur "handle" d))))
  trouve)

(defun tvtd-approx (p1 p2 / ok)
  (setq ok (= (length p1) (length p2)))
  (while (and ok p1)
    (if (> (abs (- (car p1) (car p2))) 1.0e-9) (setq ok nil))
    (setq p1 (cdr p1)
          p2 (cdr p2)))
  ok)

(deftest
  "le DXF rouvert est le document actif"
  (function
    (lambda ()
      (is-equal "blocs-attributs.dxf" (cadr (assoc "document" (tv:etat))) nil))))

(deftest
  "poignées des blocs et attributs du DXF"
  (function
    (lambda (/ h1 h2)
      (setq h1 (tvtd-handle "A1")
            h2 (tvtd-handle "Aé2"))
      (is h1 "INSERT A1")
      (is h2 "INSERT Aé2")
      (is (tvtd-approx '(10.0 20.0 0.0) (tv:poignee h1 "bloc" "TVB")) nil)
      (is (tvtd-approx '(11.0 21.0 0.0) (tv:poignee h1 "attribut" "NOM")) nil)
      (is (tvtd-approx '(10.0 18.0 0.0) (tv:poignee h1 "attribut" "UUID")) nil)
      (is (tvtd-approx '(100.0 50.0 0.0) (tv:poignee h2 "bloc" "TVB")) nil)
      (is (tvtd-approx '(98.0 52.0 0.0) (tv:poignee h2 "attribut" "NOM")) nil)
      (is (tvtd-approx '(104.0 50.0 0.0) (tv:poignee h2 "attribut" "UUID")) nil))))

(deftest
  "résolution par attribut UUID et par calque dans le DXF"
  (function
    (lambda (/ r)
      (setq r (tv:objet-par-uuid nil "uuid-attribut-1"))
      (is-equal (tvtd-handle "A1") (tv--valeur "handle" r) nil)
      (setq r (tv:objet-le-plus-proche nil "L2" '(5.0 -9.0)))
      (is (tvtd-approx '(0.0 -10.0 0.0) (tv--valeur "insertion" r)) nil))))
