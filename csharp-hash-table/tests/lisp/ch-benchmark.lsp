;;; ch-benchmark.lsp --- Benchmark : a-list, ch-hash-table, ah-hash-table.
;;;
;;; Tables de 5, 50, 500 et 5000 entrées ; clés = chaînes "key-N", valeurs =
;;; listes de 6 éléments. Opérations mesurées (microsecondes par opération) :
;;;   build   insertion de n clés distinctes dans une table vide
;;;   get     lecture d'une clé présente (échantillon de 500 clés au plus)
;;;   update  remplacement de la valeur d'une clé présente (idem)
;;;   map     parcours complet (par entrée)
;;; Une a-list impose assoc (O(n)) pour get/update/build avec unicité.
;;;
;;; Portable clautolisp / BricsCAD / AutoCAD (timer : MILLISECS).
;;; Variables d'environnement : BENCH_OUTFILE (fichier de résultats),
;;; BENCH_ENGINE (étiquette du moteur), BENCH_MIN_MS (durée minimale, 100).
;;; Point d'entrée : (C:BENCH). Lignes de résultat : RESULT|moteur|structure|n|op|us

(setq cb-*sizes* '(5 50 500 5000))
(setq cb-*out* nil)
(setq cb-*min-ms* 100)

(defun cb-line (s)
  (princ (strcat s "\n"))
  (if cb-*out* (write-line s cb-*out*)))

(defun cb-key (i) (strcat "key-" (itoa i)))
(defun cb-val (i) (list i (* 2 i) (* 3 i) "v" 'sym 1.5))

(defun cb-keys (n / i out)
  (setq i n out nil)
  (while (> i 0) (setq i (1- i)) (setq out (cons (cb-key i) out)))
  out)

;; échantillon réparti d'au plus 500 clés
(defun cb-sample (keys n / step i out)
  (setq step (if (> n 500) (/ n 500) 1) i 0 out nil)
  (foreach k keys
    (if (= 0 (rem i step)) (setq out (cons k out)))
    (setq i (1+ i)))
  (reverse out))

;; Durée de thunk répété jusqu'à cb-*min-ms* ; rend µs par opération.
(defun cb-time (thunk ops / reps t0 el done)
  (setq reps 1 done nil)
  (while (not done)
    (setq t0 (getvar "MILLISECS"))
    (repeat reps (apply thunk nil))
    (setq el (- (getvar "MILLISECS") t0))
    (if (or (>= el cb-*min-ms*) (> reps 1048576))
      (setq done T)
      (setq reps (* reps 2))))
  (/ (* el 1000.0) (* reps ops)))

(defun cb-fmt (x / s)
  (setq s (rtos x 2 3))
  (if (vl-string-search "," s) (vl-string-subst "." "," s) s))

(defun cb-report (struct n op us)
  (cb-line (strcat "RESULT|" cb-*engine* "|" struct "|" (itoa n) "|" op "|" (cb-fmt us))))

;; -- a-list ------------------------------------------------------------
(defun cb-al-put (al k v / cell)
  (if (setq cell (assoc k al))
    (subst (cons k v) cell al)
    (cons (cons k v) al)))

(defun cb-bench-alist (n keys sample / al)
  (cb-report "alist" n "build"
    (cb-time (function (lambda () (setq al nil) (foreach k keys (setq al (cb-al-put al k (cb-val 1))))))
             n))
  (setq al nil)
  (foreach k keys (setq al (cb-al-put al k (cb-val 1))))
  (cb-report "alist" n "get"
    (cb-time (function (lambda () (foreach k sample (cdr (assoc k al))))) (length sample)))
  (cb-report "alist" n "update"
    (cb-time (function (lambda () (foreach k sample (setq al (cb-al-put al k (cb-val 2)))))) (length sample)))
  (cb-report "alist" n "map"
    (cb-time (function (lambda () (foreach c al (car c)))) n)))

;; -- ah-hash-table -----------------------------------------------------
(defun cb-bench-ah (n keys sample / ht)
  (cb-report "ah" n "build"
    (cb-time (function (lambda () (setq ht (ah-make-hash-table 'equal 5 2.0 0.5))
                                  (foreach k keys (ah-puthash ht k (cb-val 1)))))
             n))
  (cb-report "ah" n "get"
    (cb-time (function (lambda () (foreach k sample (ah-gethash ht k nil)))) (length sample)))
  (cb-report "ah" n "update"
    (cb-time (function (lambda () (foreach k sample (ah-puthash ht k (cb-val 2))))) (length sample)))
  (cb-report "ah" n "map"
    (cb-time (function (lambda () (ah-maphash (function (lambda (k v) k)) ht))) n)))

;; -- ch-hash-table -----------------------------------------------------
(defun cb-bench-ch (n keys sample / ht)
  (cb-report "ch" n "build"
    (cb-time (function (lambda ()
               (if ht (ch-free-hash-table ht))
               (setq ht (ch-make-hash-table 'equal 5 2.0 0.5))
               (foreach k keys (ch-puthash ht k (cb-val 1)))))
             n))
  (cb-report "ch" n "get"
    (cb-time (function (lambda () (foreach k sample (ch-gethash ht k nil)))) (length sample)))
  (cb-report "ch" n "update"
    (cb-time (function (lambda () (foreach k sample (ch-puthash ht k (cb-val 2))))) (length sample)))
  (cb-report "ch" n "map"
    (cb-time (function (lambda () (ch-maphash (function (lambda (k v) k)) ht))) n))
  (ch-free-hash-table ht))

(defun C:BENCH (/ file n keys sample)
  (setq cb-*engine* (if (getenv "BENCH_ENGINE") (getenv "BENCH_ENGINE") "inconnu"))
  (if (getenv "BENCH_MIN_MS") (setq cb-*min-ms* (atoi (getenv "BENCH_MIN_MS"))))
  (setq file (getenv "BENCH_OUTFILE"))
  (if file (setq cb-*out* (open file "w")))
  (foreach n cb-*sizes*
    (setq keys (cb-keys n) sample (cb-sample keys n))
    (cb-bench-alist n keys sample)
    (cb-bench-ah n keys sample)
    (cb-bench-ch n keys sample))
  (cb-line "BENCH-DONE")
  (if cb-*out* (close cb-*out*))
  (princ))
