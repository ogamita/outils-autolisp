;;; ch-tests.lsp --- Tests de csharp-hash-table (API Lisp, tous moteurs).

(defsuite "csharp-hash-table")
(in-suite "csharp-hash-table")

(defun ch-test--new () (ch-make-hash-table 'equal 5 2.0 0.5))

;; Entités de test : seulement si le moteur sait en créer (CAO).
(defun ch-test--entity (/ ch-r)
  (setq ch-r (vl-catch-all-apply 'entmakex
               (list (list (cons 0 "POINT") (list 10 0.0 0.0 0.0)))))
  (if (or (vl-catch-all-error-p ch-r) (null ch-r)) nil ch-r))

(deftest "make-hash-table crée une table vide"
  (function (lambda (/ ch-table)
    (setq ch-table (ch-make-hash-table 'equal 11 2.0 0.5))
    (is (ch-hash-table-p ch-table) nil)
    (is-not (ch-hash-table-p 'foo) nil)
    (is-not (ch-hash-table-p "x") nil)
    (is-equal 0 (ch-hash-table-count ch-table) nil)
    (is-equal 'equal (ch-hash-table-test ch-table) nil)
    (is-equal 0.5 (ch-hash-table-rehash-threshold ch-table) nil)
    (is-equal 11 (ch-hash-table-size ch-table) nil))))

(deftest "arguments invalides"
  (function (lambda ()
    (signals-error (function (lambda () (ch-make-hash-table 'foo 5 2.0 0.5))) nil)
    (signals-error (function (lambda () (ch-make-hash-table 'equal 0 2.0 0.5))) nil)
    (signals-error (function (lambda () (ch-make-hash-table 'equal 5 2.0 1.5))) nil)
    (signals-error (function (lambda () (ch-gethash 'pas-une-table "a" nil))) nil))))

(deftest "puthash / gethash / found-p"
  (function (lambda (/ ch-table)
    (setq ch-table (ch-test--new))
    (is-equal 10 (ch-puthash ch-table "foo" 10) nil)
    (is-equal 10 (ch-gethash ch-table "foo" nil) nil)
    (is ch-*gethash-found-p* nil)
    (ch-puthash ch-table "foo" 20)
    (is-equal 20 (ch-gethash ch-table "foo" nil) nil)
    (is-equal 1 (ch-hash-table-count ch-table) nil)
    (is-equal 'missing (ch-gethash ch-table "bar" 'missing) nil)
    (is-not ch-*gethash-found-p* nil))))

(deftest "valeur nil distincte de clé absente"
  (function (lambda (/ ch-table)
    (setq ch-table (ch-test--new))
    (ch-puthash ch-table "foo" nil)
    (is-equal nil (ch-gethash ch-table "foo" 'missing) nil)
    (is ch-*gethash-found-p* nil)
    (is-equal 'missing (ch-gethash ch-table "bar" 'missing) nil)
    (is-not ch-*gethash-found-p* nil))))

(deftest "remhash rend la valeur retirée"
  (function (lambda (/ ch-table)
    (setq ch-table (ch-test--new))
    (ch-puthash ch-table "foo" 10)
    (is-equal 10 (ch-remhash ch-table "foo") nil)
    (is ch-*remhash-found-p* nil)
    (is-equal 0 (ch-hash-table-count ch-table) nil)
    (is-equal nil (ch-remhash ch-table "foo") nil)
    (is-not ch-*remhash-found-p* nil))))

(deftest "clrhash vide la table"
  (function (lambda (/ ch-table)
    (setq ch-table (ch-test--new))
    (ch-puthash ch-table "a" 1)
    (ch-puthash ch-table "b" '(1 2 3))
    (ch-clrhash ch-table)
    (is-equal 0 (ch-hash-table-count ch-table) nil)
    (is-equal 'no (ch-gethash ch-table "a" 'no) nil)
    (ch-puthash ch-table "a" 2)
    (is-equal 2 (ch-gethash ch-table "a" nil) nil))))

(deftest "types natifs : clés string|symbol|int -> valeurs string|int|float|symbol"
  (function (lambda (/ ch-table)
    (setq ch-table (ch-test--new))
    (ch-puthash ch-table "s" 'sym)
    (ch-puthash ch-table 'k "chaîne")
    (ch-puthash ch-table 42 3.5)
    (ch-puthash ch-table 2.5 7)
    (ch-puthash ch-table "i" 123456)
    (is-equal 'sym (ch-gethash ch-table "s" nil) nil)
    (is-equal "chaîne" (ch-gethash ch-table 'k nil) nil)
    (is-equal 3.5 (ch-gethash ch-table 42 nil) nil)
    (is-equal 7 (ch-gethash ch-table 2.5 nil) nil)
    (is-equal 123456 (ch-gethash ch-table "i" nil) nil)
    (is-equal 5 (ch-hash-table-count ch-table) nil))))

(deftest "types distincts : 1, 1.0, \"1\", symbole"
  (function (lambda (/ ch-table)
    (setq ch-table (ch-test--new))
    (ch-puthash ch-table 1 'int)
    (ch-puthash ch-table 1.0 'real)
    (ch-puthash ch-table "1" 'str)
    (ch-puthash ch-table 'one 'sym)
    (is-equal 4 (ch-hash-table-count ch-table) nil)
    (is-equal 'int (ch-gethash ch-table 1 nil) nil)
    (is-equal 'real (ch-gethash ch-table 1.0 nil) nil)
    (is-equal 'str (ch-gethash ch-table "1" nil) nil)
    (is-equal 'sym (ch-gethash ch-table 'one nil) nil))))

(deftest "valeurs T et nil, clés T et nil"
  (function (lambda (/ ch-table)
    (setq ch-table (ch-test--new))
    (ch-puthash ch-table T 'vrai)
    (ch-puthash ch-table nil 'faux)
    (ch-puthash ch-table "x" T)
    (is-equal 'vrai (ch-gethash ch-table T nil) nil)
    (is-equal 'faux (ch-gethash ch-table nil 'absent) nil)
    (is ch-*gethash-found-p* nil)
    (is-equal T (ch-gethash ch-table "x" nil) nil))))

(deftest "clés listes (structurelles, imbriquées, avec symboles)"
  (function (lambda (/ ch-table)
    (setq ch-table (ch-test--new))
    (ch-puthash ch-table '(1 "a" (b 2.5)) 'trouve)
    (is-equal 'trouve (ch-gethash ch-table (list 1 "a" (list 'b 2.5)) nil) nil)
    (is-equal 'no (ch-gethash ch-table '(1 "a" (b 2.6)) 'no) nil))))

(deftest "valeurs listes (boîtes cachées) : identité et restitution"
  (function (lambda (/ ch-table ch-list)
    (setq ch-table (ch-test--new))
    (setq ch-list (list 1 "deux" '(3 4)))
    (ch-puthash ch-table "l" ch-list)
    (is-equal ch-list (ch-gethash ch-table "l" nil) nil)
    (is (eq ch-list (ch-gethash ch-table "l" nil)) nil)
    (is-equal 1 (ch-hash-table-count ch-table) nil))))

(deftest "remplacer ou retirer une valeur liste"
  (function (lambda (/ ch-table)
    (setq ch-table (ch-test--new))
    (ch-puthash ch-table "l" '(1 2))
    (ch-puthash ch-table "l" '(3 4))
    (is-equal '(3 4) (ch-gethash ch-table "l" nil) nil)
    (is-equal '(3 4) (ch-remhash ch-table "l") nil)
    (is-equal 0 (ch-hash-table-count ch-table) nil)
    (ch-puthash ch-table "m" '(5))
    (ch-clrhash ch-table)
    (is-equal nil (ch-gethash ch-table "m" nil) nil))))

(deftest "maphash visite chaque entrée une fois"
  (function (lambda (/ ch-table ch-sum ch-n)
    (setq ch-table (ch-test--new) ch-sum 0 ch-n 0)
    (foreach ch-i '(1 2 3 4 5) (ch-puthash ch-table ch-i (* ch-i 10)))
    (ch-puthash ch-table "liste" '(a b))
    (ch-maphash
      (function (lambda (ch-k ch-v)
        (setq ch-n (1+ ch-n))
        (if (= (type ch-k) 'INT) (setq ch-sum (+ ch-sum ch-v)))))
      ch-table)
    (is-equal 6 ch-n nil)
    (is-equal 150 ch-sum nil))))

(deftest "maphash : la fonction peut modifier la table"
  (function (lambda (/ ch-table)
    (setq ch-table (ch-test--new))
    (foreach ch-i '(1 2 3) (ch-puthash ch-table ch-i ch-i))
    (ch-maphash (function (lambda (ch-k ch-v) (ch-remhash ch-table ch-k))) ch-table)
    (is-equal 0 (ch-hash-table-count ch-table) nil))))

(deftest "croissance : 3000 insertions, relecture, suppression"
  (function (lambda (/ ch-table ch-i ch-ok)
    (setq ch-table (ch-test--new) ch-i 0 ch-ok T)
    (while (< ch-i 3000)
      (ch-puthash ch-table (strcat "k" (itoa ch-i)) ch-i)
      (setq ch-i (1+ ch-i)))
    (is-equal 3000 (ch-hash-table-count ch-table) nil)
    (setq ch-i 0)
    (while (< ch-i 3000)
      (if (/= ch-i (ch-gethash ch-table (strcat "k" (itoa ch-i)) nil)) (setq ch-ok nil))
      (setq ch-i (1+ ch-i)))
    (is ch-ok nil)
    (setq ch-i 0)
    (while (< ch-i 3000)
      (ch-remhash ch-table (strcat "k" (itoa ch-i)))
      (setq ch-i (1+ ch-i)))
    (is-equal 0 (ch-hash-table-count ch-table) nil))))

(deftest "handles (chaînes) : handle -> x et x -> handle"
  (function (lambda (/ ch-h->x ch-x->h)
    (setq ch-h->x (ch-test--new) ch-x->h (ch-test--new))
    (ch-puthash ch-h->x "2A" '("objet" 1))
    (ch-puthash ch-x->h "objet" "2A")
    (is-equal '("objet" 1) (ch-gethash ch-h->x "2A" nil) nil)
    (is-equal "2A" (ch-gethash ch-x->h "objet" nil) nil))))

(deftest "entités : ename -> handle, handle -> ename, ename -> ename"
  (function (lambda (/ ch-e1 ch-e2 ch-e->h ch-h->e ch-h1)
    (setq ch-e1 (ch-test--entity))
    (setq ch-e2 (ch-test--entity))
    (if (or (null ch-e1) (null ch-e2))
      (princ "\n  (pas d'entité : test ignoré sur ce moteur)")
      (progn
        (setq ch-e->h (ch-test--new) ch-h->e (ch-test--new))
        (setq ch-h1 (ch-entity-handle ch-e1))
        (is (= (type ch-h1) 'STR) nil)
        (ch-puthash ch-e->h ch-e1 ch-h1)
        (ch-puthash ch-e->h ch-e2 (ch-entity-handle ch-e2))
        (ch-puthash ch-h->e ch-h1 ch-e1)
        (ch-puthash ch-h->e (ch-entity-handle ch-e2) ch-e2)
        (is-equal 2 (ch-hash-table-count ch-e->h) nil)
        (is-equal ch-h1 (ch-gethash ch-e->h ch-e1 nil) nil)
        (is (eq ch-e1 (ch-gethash ch-h->e ch-h1 nil)) nil)
        (is (eq ch-e2 (ch-gethash ch-h->e (ch-entity-handle ch-e2) nil)) nil)
        ;; handent sur le handle relu rend la même entité
        (is (eq ch-e1 (ch-handle-entity (ch-gethash ch-e->h ch-e1 nil))) nil)
        ;; entité en valeur : identité préservée
        (ch-puthash ch-e->h "e" ch-e1)
        (is (eq ch-e1 (ch-gethash ch-e->h "e" nil)) nil))))))

(deftest "sxhash stable"
  (function (lambda ()
    (is-equal (ch-sxhash "abc" 'equal) (ch-sxhash "abc" 'equal) nil)
    (is-equal (ch-sxhash 'foo 'equal) (ch-sxhash 'foo 'equal) nil)
    (is (/= (ch-sxhash "abc" 'equal) (ch-sxhash "abd" 'equal)) nil))))

(deftest "free-hash-table"
  (function (lambda (/ ch-table)
    (setq ch-table (ch-test--new))
    (ch-puthash ch-table "l" '(1 2))
    (ch-free-hash-table ch-table)
    (is-not (ch-hash-table-p ch-table) nil)
    (signals-error (function (lambda () (ch-gethash ch-table "l" nil))) nil))))

(deftest "test EQ : les clés listes sont refusées"
  (function (lambda (/ ch-table)
    (setq ch-table (ch-make-hash-table (quote eq) 5 2.0 0.5))
    (ch-puthash ch-table 1 (quote ok))
    (is-equal (quote ok) (ch-gethash ch-table 1 nil) nil)
    (signals-error
      (function (lambda () (ch-puthash ch-table (list 1 2) 1))) nil))))

(princ)
