;;; ch-reference-backend.lsp --- Backend de référence en pur AutoLISP.
;;;
;;; Fournit les primitives ch--* (même protocole que la DLL C#) au-dessus de
;;; autolisp-hash-table, pour exécuter la couche csharp-hash-table.lsp et ses
;;; tests là où la DLL ne se charge pas (clautolisp). Ce backend ne sert PAS
;;; à mesurer les performances de la DLL. Pas d'ename (clautolisp n'en a pas).
;;; Pré-requis : autolisp-vector.lsp et autolisp-hash-table.lsp chargés.

(setq ch--ref-next 0)

(defun ch--ref-table (ch-id)
  (if (and (= (type ch-id) 'INT)
           (boundp (read (strcat "ch--ref-" (itoa ch-id))))
           (vl-symbol-value (read (strcat "ch--ref-" (itoa ch-id)))))
    (vl-symbol-value (read (strcat "ch--ref-" (itoa ch-id))))
    nil))

(defun ch--ref-list-key-p (ch-k)
  (and (= (type ch-k) 'LIST) (not (ch--tagged-p ch-k))))

(defun ch--ref-boxes (ch-ht / ch-out)
  (ah-maphash
    (function (lambda (ch-k ch-v)
      (if (and (ch--tagged-p ch-v) (= (cadr ch-v) 1))
        (setq ch-out (cons (caddr ch-v) ch-out)))))
    ch-ht)
  ch-out)

(defun ch--new (ch-equal-p)
  (setq ch--ref-next (1+ ch--ref-next))
  (set (read (strcat "ch--ref-" (itoa ch--ref-next)))
       (cons ch-equal-p (ah-make-hash-table 'equal 5 2.0 0.5)))
  (list 1 ch--ref-next))

(defun ch--free (ch-id / ch-t ch-boxes)
  (setq ch-t (ch--ref-table ch-id))
  (if (null ch-t)
    (list -1 "table inconnue ou déjà libérée")
    (progn (setq ch-boxes (ch--ref-boxes (cdr ch-t)))
           (set (read (strcat "ch--ref-" (itoa ch-id))) nil)
           (cons 1 ch-boxes))))

(defun ch--count (ch-id / ch-t)
  (setq ch-t (ch--ref-table ch-id))
  (if ch-t (list 1 (ah-hash-table-count (cdr ch-t)))
    (list -1 "table inconnue ou déjà libérée")))

(defun ch--get (ch-id ch-key / ch-t ch-v)
  (setq ch-t (ch--ref-table ch-id))
  (cond
    ((null ch-t) (list -1 "table inconnue ou déjà libérée"))
    ((and (not (car ch-t)) (ch--ref-list-key-p ch-key))
     (list -1 "clé liste : le test EQ n'est pas admis (utiliser EQUAL)"))
    (T (setq ch-v (ah-gethash (cdr ch-t) ch-key nil))
       (if ah-*gethash-found-p* (list 1 ch-v) (list 0)))))

(defun ch--put (ch-id ch-key ch-value / ch-t ch-old ch-found)
  (setq ch-t (ch--ref-table ch-id))
  (cond
    ((null ch-t) (list -1 "table inconnue ou déjà libérée"))
    ((and (not (car ch-t)) (ch--ref-list-key-p ch-key))
     (list -1 "clé liste : le test EQ n'est pas admis (utiliser EQUAL)"))
    ((and (= (type ch-value) 'LIST) (not (ch--tagged-p ch-value)))
     (list -1 "valeur liste non encapsulée (le Lisp doit la mettre en boîte)"))
    (T (setq ch-old (ah-gethash (cdr ch-t) ch-key nil))
       (setq ch-found ah-*gethash-found-p*)
       (ah-puthash (cdr ch-t) ch-key ch-value)
       (if ch-found (list 1 ch-old) (list 0)))))

(defun ch--rem (ch-id ch-key / ch-t ch-old)
  (setq ch-t (ch--ref-table ch-id))
  (if (null ch-t)
    (list -1 "table inconnue ou déjà libérée")
    (progn (setq ch-old (ah-remhash (cdr ch-t) ch-key))
           (if ah-*remhash-found-p* (list 1 ch-old) (list 0)))))

(defun ch--clr (ch-id / ch-t ch-boxes)
  (setq ch-t (ch--ref-table ch-id))
  (if (null ch-t)
    (list -1 "table inconnue ou déjà libérée")
    (progn (setq ch-boxes (ch--ref-boxes (cdr ch-t)))
           (ah-clrhash (cdr ch-t))
           (cons 1 ch-boxes))))

(defun ch--entries (ch-id / ch-t ch-out)
  (setq ch-t (ch--ref-table ch-id))
  (if (null ch-t)
    (list -1 "table inconnue ou déjà libérée")
    (progn
      (ah-maphash
        (function (lambda (ch-k ch-v) (setq ch-out (cons ch-v (cons ch-k ch-out)))))
        (cdr ch-t))
      (cons 1 (reverse ch-out)))))

(defun ch--sxhash (ch-key)
  (list 1 (ah-sxhash ch-key 'equal)))

(defun ch--version ()
  (list 1 "reference"))

(princ "")
