;;; csharp-hash-table.lsp --- Tables de hachage AutoLISP adossées à une DLL .NET
;;;
;;; Même API que autolisp-hash-table, préfixe ch- au lieu de ah-.
;;; La table vit côté C# (csharp-hash-table-acad.dll / -bricscad.dll) ;
;;; ce fichier ne contient que la couche de conversion et d'appel.
;;;
;;; Pré-requis : les primitives ch--new, ch--get, ch--put, ch--rem,
;;; ch--clr, ch--entries, ch--count, ch--free, ch--sxhash, ch--version,
;;; fournies soit par la DLL (ch-load-dll), soit par le backend de
;;; référence src/lisp/ch-reference-backend.lsp (pur Lisp, clautolisp).
;;;
;;; API publique :
;;;   ch-load-dll
;;;   ch-make-hash-table  ch-hash-table-p  ch-hash-table-count
;;;   ch-hash-table-size  ch-hash-table-test  ch-hash-table-rehash-threshold
;;;   ch-gethash  ch-puthash  ch-remhash  ch-clrhash  ch-maphash
;;;   ch-sxhash  ch-free-hash-table
;;;   ch-entity-handle  ch-handle-entity

(vl-load-com)

(setq ch-*gethash-found-p* nil)
(setq ch-*remhash-found-p* nil)
(setq ch--counter 0)
(setq ch--tag -559038737) ; sentinelle des symboles et boîtes sur le fil
(setq ch--free-boxes nil)

(defun ch--error (ch-message)
  (vl-exit-with-error (strcat "ch-hash-table: " ch-message)))

;;; -- Codage Lisp <-> C# --------------------------------------------------
;;; Natifs : nil, T, chaîne, entier, réel, ename. Symbole : (TAG 0 "NOM") sur
;;; le fil (AutoCAD refuse les symboles comme arguments d'une LispFunction).
;;; Valeur non native (liste, pickset, vla-object...) : « boîte » = symbole
;;; généré ch--box-N portant la valeur, vue du C# comme (TAG 1 "CH--BOX-N").

(defun ch--atom-p (ch-x)
  (or (null ch-x) (eq ch-x T)
      (member (type ch-x) '(STR INT REAL ENAME))))

(defun ch--enc-key (ch-k / ch-out ch-rest)
  (cond
    ((ch--atom-p ch-k) ch-k)
    ((= (type ch-k) 'SYM) (list ch--tag 0 (vl-symbol-name ch-k)))
    ((= (type ch-k) 'LIST)
     (setq ch-out nil ch-rest ch-k)
     (while (= (type ch-rest) 'LIST)
       (setq ch-out (cons (ch--enc-key (car ch-rest)) ch-out))
       (setq ch-rest (cdr ch-rest)))
     (if ch-rest (ch--error "dotted pairs are not supported in keys"))
     (reverse ch-out))
    (T (ch--error (strcat "unsupported key type "
                          (vl-princ-to-string (type ch-k)))))))

(defun ch--new-box-symbol ()
  (if ch--free-boxes
    (progn (setq ch-sym (car ch--free-boxes))
           (setq ch--free-boxes (cdr ch--free-boxes))
           ch-sym)
    (progn (setq ch--counter (1+ ch--counter))
           (read (strcat "ch--box-" (itoa ch--counter))))))

(defun ch--release-box (ch-sym)
  (set ch-sym nil)
  (setq ch--free-boxes (cons ch-sym ch--free-boxes)))

(defun ch--enc-value (ch-v / ch-sym)
  (cond
    ((ch--atom-p ch-v) ch-v)
    ((= (type ch-v) 'SYM) (list ch--tag 0 (vl-symbol-name ch-v)))
    (T (setq ch-sym (ch--new-box-symbol))
       (set ch-sym ch-v)
       (list ch--tag 1 (vl-symbol-name ch-sym)))))

(defun ch--tagged-p (ch-x)
  (and (= (type ch-x) 'LIST)
       (equal (car ch-x) ch--tag)
       (= (type (caddr ch-x)) 'STR)))

;; Décodage d'une valeur ou clé reçue du C#.
(defun ch--dec (ch-x)
  (cond
    ((ch--tagged-p ch-x)
     (if (= (cadr ch-x) 0)
       (read (caddr ch-x))
       (vl-symbol-value (read (caddr ch-x)))))
    ((= (type ch-x) 'LIST) (mapcar 'ch--dec ch-x))
    (T ch-x)))

(defun ch--release-wire (ch-x)
  (if (and (ch--tagged-p ch-x) (= (cadr ch-x) 1))
    (ch--release-box (read (caddr ch-x)))))

(defun ch--chk (ch-r)
  (if (and ch-r (= (car ch-r) -1))
    (ch--error (cadr ch-r)))
  ch-r)

(defun ch--release-names (ch-names)
  (foreach ch-name ch-names
    (ch--release-box (read ch-name))))

;;; -- Chargement de la DLL ---------------------------------------------------

(defun ch-load-dll (ch-path / ch-r)
  ;; NETLOAD n'a pas de valeur de retour : on vérifie par ch--version.
  (command "_.NETLOAD" ch-path)
  (setq ch-r (vl-catch-all-apply 'ch--version nil))
  (if (or (vl-catch-all-error-p ch-r) (null ch-r) (/= (car ch-r) 1))
    (ch--error (strcat "DLL not loaded: " ch-path)))
  (cadr ch-r))

;;; -- Objet table --------------------------------------------------------------
;;; symbole ch-hash-table-N, de valeur
;;;   (CH-HASH-TABLE id test size rehash-size rehash-threshold)

(defun ch-hash-table-p (ch-object / ch-v)
  (and (= (type ch-object) 'SYM)
       (boundp ch-object)
       (setq ch-v (vl-symbol-value ch-object))
       (= (type ch-v) 'LIST)
       (eq (car ch-v) 'CH-HASH-TABLE)))

(defun ch--require (ch-table)
  (if (not (ch-hash-table-p ch-table))
    (ch--error (strcat "expected ch-hash-table, got "
                       (vl-princ-to-string ch-table))))
  (cadr (vl-symbol-value ch-table)))

(defun ch-make-hash-table (ch-test ch-size ch-rehash-size ch-rehash-threshold
                           / ch-r ch-table)
  (setq ch-test (if ch-test ch-test 'equal))
  (if (not (member ch-test '(eq equal)))
    (ch--error "supported tests are eq and equal"))
  (setq ch-size (if ch-size ch-size 5))
  (setq ch-rehash-size (if ch-rehash-size ch-rehash-size 2.0))
  (setq ch-rehash-threshold (if ch-rehash-threshold ch-rehash-threshold 0.5))
  (if (or (/= (type ch-size) 'INT) (<= ch-size 0))
    (ch--error "size must be a positive integer"))
  (if (not (numberp ch-rehash-size)) (ch--error "rehash-size must be numeric"))
  (if (not (numberp ch-rehash-threshold)) (ch--error "rehash-threshold must be numeric"))
  (if (or (<= ch-rehash-threshold 0.0) (>= ch-rehash-threshold 1.0))
    (ch--error "rehash-threshold must be > 0 and < 1"))
  (setq ch-r (ch--chk (ch--new (if (eq ch-test 'equal) T nil))))
  (setq ch--counter (1+ ch--counter))
  (setq ch-table (read (strcat "ch-hash-table-" (itoa ch--counter))))
  (set ch-table (list 'CH-HASH-TABLE (cadr ch-r) ch-test ch-size
                      ch-rehash-size ch-rehash-threshold))
  ch-table)

(defun ch-hash-table-count (ch-table)
  (cadr (ch--chk (ch--count (ch--require ch-table)))))

;; La croissance est gérée par le C# : « size » rend la taille demandée.
(defun ch-hash-table-size (ch-table)
  (ch--require ch-table)
  (nth 3 (vl-symbol-value ch-table)))

(defun ch-hash-table-test (ch-table)
  (ch--require ch-table)
  (nth 2 (vl-symbol-value ch-table)))

(defun ch-hash-table-rehash-threshold (ch-table)
  (ch--require ch-table)
  (nth 5 (vl-symbol-value ch-table)))

(defun ch-gethash (ch-table ch-key ch-default / ch-r)
  (setq ch-r (ch--chk (ch--get (ch--require ch-table) (ch--enc-key ch-key))))
  (if (= (car ch-r) 1)
    (progn (setq ch-*gethash-found-p* T)
           (ch--dec (cadr ch-r)))
    (progn (setq ch-*gethash-found-p* nil)
           ch-default)))

(defun ch-puthash (ch-table ch-key ch-value / ch-id ch-r)
  (setq ch-id (ch--require ch-table))
  (setq ch-r (ch--chk (ch--put ch-id (ch--enc-key ch-key) (ch--enc-value ch-value))))
  (if (= (car ch-r) 1) (ch--release-wire (cadr ch-r)))
  ch-value)

(defun ch-remhash (ch-table ch-key / ch-r ch-old)
  (setq ch-r (ch--chk (ch--rem (ch--require ch-table) (ch--enc-key ch-key))))
  (if (= (car ch-r) 1)
    (progn (setq ch-*remhash-found-p* T)
           (setq ch-old (ch--dec (cadr ch-r)))
           (ch--release-wire (cadr ch-r))
           ch-old)
    (progn (setq ch-*remhash-found-p* nil)
           nil)))

(defun ch-clrhash (ch-table)
  (ch--release-names (cdr (ch--chk (ch--clr (ch--require ch-table)))))
  ch-table)

;; Parcourt un instantané : (function k v) peut modifier la table.
(defun ch-maphash (ch-function ch-table / ch-r ch-rest)
  (setq ch-r (ch--chk (ch--entries (ch--require ch-table))))
  (setq ch-rest (cdr ch-r))
  (while ch-rest
    (apply ch-function (list (ch--dec (car ch-rest)) (ch--dec (cadr ch-rest))))
    (setq ch-rest (cddr ch-rest)))
  ch-table)

(defun ch-sxhash (ch-value ch-test)
  (cadr (ch--chk (ch--sxhash (ch--enc-key ch-value)))))

;; Libère la table côté C# (les tables ne sont pas ramassées automatiquement).
(defun ch-free-hash-table (ch-table)
  (ch--release-names (cdr (ch--chk (ch--free (ch--require ch-table)))))
  (set ch-table nil)
  nil)

;;; -- Handles d'entités ---------------------------------------------------------

(defun ch-entity-handle (ch-ename)
  (cdr (assoc 5 (entget ch-ename))))

(defun ch-handle-entity (ch-handle)
  (handent ch-handle))

(princ "")
