;;; validation-tests.lsp --- Tests sans CAO de la sonde autolisp-validation
;;;
;;; Chargés après autolisp-test/test-framework.lsp, src/autolisp-validation.lsp
;;; et tests/donnees/fabriquer-dessin.lsp. Le répertoire de travail des
;;; tests est tests/.travail/ (AUTOLISP_TEST_PROJECT_DIR, posé par
;;; makefiles/common.mk) ; il est vidé par « make clean ».

(defsuite "autolisp-validation")
(in-suite "autolisp-validation")

;;; ------------------------------------------------------------------
;;; Aides
;;; ------------------------------------------------------------------

(defun tvt-projet (/ v)
  (setq v (getenv "AUTOLISP_TEST_PROJECT_DIR"))
  (if (and v (/= v "")) (tv--chemin v) "."))

(defun tvt-travail (nom)
  (strcat (tvt-projet) "/tests/.travail/" nom))

(defun tvt-approx (a b tol)
  (< (abs (- a b)) tol))

(defun tvt-point-approx (p1 p2 tol / ok)
  (setq ok (= (length p1) (length p2)))
  (while (and ok p1)
    (if (not (tvt-approx (car p1) (car p2) tol)) (setq ok nil))
    (setq p1 (cdr p1)
          p2 (cdr p2)))
  ok)

(defun tvt-handle-insert (valeur-nom / trouve d)
  ;; Handle de l'INSERT TVB dont l'attribut NOM vaut VALEUR-NOM.
  (foreach d (tv:objets-par-bloc nil "TVB" "NOM" valeur-nom)
    (if (null trouve) (setq trouve (tv--valeur "handle" d))))
  trouve)

(defun tvt-dessin-pret ()
  ;; Le dessin de test est construit une fois dans le dessin courant.
  (if (not (tvt-handle-insert "A1"))
    (tvt-fabriquer-dessin)))

;;; ------------------------------------------------------------------
;;; Coordonnées écran (conversion pure)
;;; ------------------------------------------------------------------

(deftest
  "tv:dcs->canevas : le centre de la vue est au centre du canevas"
  (function
    (lambda ()
      (is (tvt-point-approx '(400.0 300.0)
                            (tv:dcs->canevas '(50.0 20.0 0.0) '(50.0 20.0 0.0) 100.0 '(800 600))
                            1.0e-9)
          nil))))

(deftest
  "tv:dcs->canevas : y croît vers le bas, échelle = hauteur en pixels / VIEWSIZE"
  (function
    (lambda ()
      ;; Vue de 100 unités de haut sur 600 pixels : 6 pixels par unité.
      (is (tvt-point-approx '(460.0 240.0)
                            (tv:dcs->canevas '(60.0 30.0 0.0) '(50.0 20.0 0.0) 100.0 '(800 600))
                            1.0e-9)
          nil)
      ;; Coins de la vue : haut gauche (0 0), bas droit (800 600).
      (is (tvt-point-approx '(0.0 0.0)
                            (tv:dcs->canevas (list (- 50.0 (/ 800.0 12.0)) 70.0 0.0)
                                             '(50.0 20.0 0.0) 100.0 '(800 600))
                            1.0e-9)
          nil)
      (is (tvt-point-approx '(800.0 600.0)
                            (tv:dcs->canevas (list (+ 50.0 (/ 800.0 12.0)) -30.0 0.0)
                                             '(50.0 20.0 0.0) 100.0 '(800 600))
                            1.0e-9)
          nil))))

(deftest
  "tv:dcs->canevas refuse une vue de hauteur nulle"
  (function
    (lambda ()
      (signals-error
        (function (lambda () (tv:dcs->canevas '(0.0 0.0 0.0) '(0.0 0.0 0.0) 0.0 '(800 600))))
        nil))))

(deftest
  "tv:ecran convertit un point en pixels entiers sur une vue de dessus"
  (function
    (lambda (/ r)
      ;; Sous clautolisp la vue est vide (VIEWSIZE = 0) : seule la vue de
      ;; dessus et l'erreur de hauteur nulle sont vérifiables.
      (is (tv--vue-de-dessus-p) "vue de dessus attendue")
      (if (> (getvar "VIEWSIZE") 0.0)
        (progn
          (setq r (tv:ecran (getvar "VIEWCTR")))
          (is-equal (list (/ (car (getvar "SCREENSIZE")) 2) (/ (cadr (getvar "SCREENSIZE")) 2))
                    r nil))
        (signals-error (function (lambda () (tv:ecran '(0.0 0.0 0.0)))) nil)))))

(deftest
  "tv--fenetre-zoom : l'objet occupe 1 - 2 MARGE de la fenêtre"
  (function
    (lambda (/ f)
      (setq f (tv--fenetre-zoom '((0.0 0.0 0.0) (10.0 4.0 0.0)) 0.25))
      (is (tvt-point-approx '(-5.0 -2.0 0.0) (car f) 1.0e-9) nil)
      (is (tvt-point-approx '(15.0 6.0 0.0) (cadr f) 1.0e-9) nil)
      ;; Objet ponctuel : fenêtre de hauteur minimale.
      (setq f (tv--fenetre-zoom '((3.0 3.0 0.0) (3.0 3.0 0.0)) 0.1))
      (is (tvt-approx (- (cadr (cadr f)) (cadr (car f))) *tv:hauteur-zoom-minimale* 1.0e-9) nil)
      (signals-error (function (lambda () (tv--fenetre-zoom '((0.0 0.0 0.0) (1.0 1.0 0.0)) 0.5))) nil))))

;;; ------------------------------------------------------------------
;;; Impression des valeurs
;;; ------------------------------------------------------------------

(deftest
  "tv:imprimer garde la pleine précision des réels"
  (function
    (lambda ()
      (is-equal "(1 2.5 \"a\" (1234567.123456789) (1 . 2) nil T)"
                (tv:imprimer (list 1 2.5 "a" (list 1234567.123456789) (cons 1 2) nil t))
                nil)
      (is-equal "10.0" (tv:imprimer 10.0) nil)
      (is-equal "-0.125" (tv:imprimer -0.125) nil)
      (is-equal "0.0" (tv:imprimer 0.0) nil)
      (is (equal 1.0e-9 (read (tv:imprimer 1.0e-9)) 1.0e-20) "petit réel relu")
      (is (equal 11.726125508546831 (read (tv:imprimer 11.726125508546831)) 1.0e-12)
          "réel relu à 1e-12 près"))))

;;; ------------------------------------------------------------------
;;; Installation, journal, requêtes
;;; ------------------------------------------------------------------

(deftest
  "tv:installer crée sonde/ et resultats/, écrit SONDE-PRETE, idempotente"
  (function
    (lambda (/ travail lignes)
      (setq travail (tvt-travail "installer"))
      (is-equal travail (tv:installer travail) nil)
      (is (vl-file-directory-p (strcat travail "/sonde/resultats")) "resultats/ créé")
      (is-equal travail (tv:travail) "tableau noir")
      (setq lignes (tv--lire-lignes (strcat travail "/sonde/journal.txt")))
      (is (wcmatch (last lignes) "#*\tSONDE-PRETE\t*") (last lignes))
      (is (wcmatch (last lignes) (strcat "*\t" *tv:version*)) "version")
      ;; Deuxième installation : pas de réacteurs en double.
      (tv:installer travail)
      (is-equal 4 (tv:desinstaller) "4 réacteurs, une seule fois")
      (is-equal 0 (tv:desinstaller) "plus de réacteur"))))

(deftest
  "journal : horodatage, type et champ séparés par des tabulations"
  (function
    (lambda (/ travail ligne champs)
      (setq travail (tvt-travail "journal"))
      (vl-file-delete (strcat travail "/sonde/journal.txt"))
      (tv:installer travail)
      (tv:journaliser "MARQUE" "a\tb\nc é")
      (setq ligne (last (tv--lire-lignes (strcat travail "/sonde/journal.txt"))))
      (is (wcmatch ligne "#*\tMARQUE\ta b c é") ligne)
      ;; Doublon immédiat ignoré, ligne différente écrite.
      (tv:journaliser "MARQUE" "a\tb\nc é")
      (tv:journaliser "MARQUE" "autre")
      (setq champs (tv--lire-lignes (strcat travail "/sonde/journal.txt")))
      (is-equal 3 (length champs) "SONDE-PRETE + 2 MARQUE")
      (tv:desinstaller))))

(deftest
  "tv:repondre écrit OK puis la valeur, sans fichier temporaire restant"
  (function
    (lambda (/ travail chemin)
      (setq travail (tvt-travail "repondre"))
      (tv:installer travail)
      (setq chemin (tv:repondre 7 '(list 1 2.5 "é")))
      (is-equal (strcat travail "/sonde/resultats/7.txt") chemin nil)
      (is-equal '("OK" "(1 2.5 \"é\")") (tv--lire-lignes chemin) nil)
      (is (not (findfile (strcat travail "/sonde/resultats/7.tmp"))) "pas de .tmp")
      ;; Réponse remplacée si la requête est rejouée.
      (tv:repondre 7 '(+ 1 2))
      (is-equal '("OK" "3") (tv--lire-lignes chemin) nil)
      (tv:desinstaller))))

(deftest
  "tv:repondre écrit ECHEC puis le message sur une erreur"
  (function
    (lambda (/ travail lignes)
      (setq travail (tvt-travail "repondre"))
      (tv:installer travail)
      (setq lignes (tv--lire-lignes (tv:repondre 8 '(tv--erreur "échec voulu"))))
      (is-equal "ECHEC" (car lignes) nil)
      (is (wcmatch (cadr lignes) "*échec voulu*") (cadr lignes))
      (is-equal 2 (length lignes) "message sur une ligne")
      (tv:desinstaller))))

(deftest
  "TVSONDE traite sonde/requetes/<n>.lsp par numéro et les supprime"
  (function
    (lambda (/ travail requetes f)
      (setq travail (tvt-travail "requetes"))
      (tv:installer travail)
      (setq requetes (strcat travail "/sonde/requetes"))
      (tv--creer-repertoire requetes)
      (setq f (open (strcat requetes "/10.lsp") "w"))
      (write-line "(setq tvt-x 40) ; commentaire" f)
      (write-line "(+ tvt-x 2)" f)
      (close f)
      (setq f (open (strcat requetes "/9.lsp") "w"))
      (write-line "(setq tvt-x 1)" f)
      (close f)
      (setq f (open (strcat requetes "/11.lsp") "w"))
      (write-line "(+ 1" f)
      (close f)
      (C:TVSONDE)
      (is-equal '("OK" "1") (tv--lire-lignes (strcat travail "/sonde/resultats/9.txt")) nil)
      (is-equal '("OK" "42") (tv--lire-lignes (strcat travail "/sonde/resultats/10.txt")) nil)
      (is-equal "ECHEC" (car (tv--lire-lignes (strcat travail "/sonde/resultats/11.txt"))) nil)
      (is-equal nil (vl-directory-files requetes "*.lsp" 1) "requêtes supprimées")
      (tv:desinstaller))))

;;; ------------------------------------------------------------------
;;; État et documents
;;; ------------------------------------------------------------------

(deftest
  "tv:etat et tv:documents décrivent le document actif"
  (function
    (lambda (/ etat docs)
      (setq etat (tv:etat))
      (is-equal 0 (cadr (assoc "cmdactive" etat)) nil)
      (is-equal (getvar "DWGNAME") (cadr (assoc "document" etat)) nil)
      (is-equal "clautolisp" (cadr (assoc "cao" etat)) nil)
      (is-equal *tv:version* (cadr (assoc "sonde" etat)) nil)
      (setq docs (tv:documents))
      (is-equal (cadr (assoc "documents" etat)) (length docs) nil)
      (is-equal 1 (caddr (assoc (getvar "DWGNAME") docs)) "actif")
      (is (tv--document (getvar "DWGNAME")) "désignation par nom")
      (is (tv--document "*") "désignation par motif")
      (signals-error (function (lambda () (tv--document "absent.dwg"))) nil))))

;;; ------------------------------------------------------------------
;;; Résolution d'objets
;;; ------------------------------------------------------------------

(deftest
  "tv:objets-par-bloc trouve les blocs par nom et attribut (motifs, casse ignorée)"
  (function
    (lambda (/ r)
      (tvt-dessin-pret)
      (setq r (tv:objets-par-bloc nil "tvb" nil nil))
      (is-equal 2 (length r) "deux INSERT TVB")
      (setq r (tv:objets-par-bloc nil "TVB" "nom" "aé*"))
      (is-equal 1 (length r) nil)
      (is-equal "INSERT" (tv--valeur "type" (car r)) nil)
      (is-equal "L1" (tv--valeur "calque" (car r)) nil)
      (is-equal "TVB" (tv--valeur "bloc" (car r)) nil)
      (is (tvt-point-approx '(100.0 50.0 0.0) (tv--valeur "insertion" (car r)) 1.0e-9) nil)
      (is-equal '("NOM" "UUID") (mapcar 'car (tv--valeur "attributs" (car r))) nil)
      (is (= 2 (length (tv--valeur "boite" (car r)))) "boîte englobante"))))

(deftest
  "tv:objet-par-handle et tv:objet"
  (function
    (lambda (/ h r)
      (tvt-dessin-pret)
      (setq h (tvt-handle-insert "A1"))
      (setq r (tv:objet-par-handle nil h))
      (is-equal h (tv--valeur "handle" r) nil)
      (is-equal (getvar "DWGNAME") (tv--valeur "document" r) nil)
      (is-equal r (tv:objet h) "par handle")
      (is-equal r (tv:objet r) "par description")
      (is-equal nil (tv:objet-par-handle nil "FFFFFF") "handle absent"))))

(deftest
  "tv:objet-par-uuid : xdata SCHMSPLUS de premier niveau, puis attribut UUID"
  (function
    (lambda (/ r)
      (tvt-dessin-pret)
      (setq r (tv:objet-par-uuid nil "UUID-XDATA-LIGNE"))
      (is-equal "LINE" (tv--valeur "type" r) nil)
      (is-equal nil (tv:objet-par-uuid nil "uuid-imbrique") "UUID imbriqué ignoré")
      (setq r (tv:objet-par-uuid nil "uuid-attribut-2"))
      (is-equal "INSERT" (tv--valeur "type" r) nil)
      (is (tvt-point-approx '(100.0 50.0 0.0) (tv--valeur "insertion" r) 1.0e-9) nil))))

(deftest
  "tv:objet-le-plus-proche : par calque et distance"
  (function
    (lambda (/ r)
      (tvt-dessin-pret)
      (setq r (tv:objet-le-plus-proche nil "l2" '(5.0 -28.0)))
      (is-equal "LINE" (tv--valeur "type" r) nil)
      (is (tvt-point-approx '(0.0 -30.0 0.0) (tv--valeur "insertion" r) 1.0e-9) nil)
      (is (tvt-approx 2.0 (tv--valeur "distance" r) 1.0e-9) nil)
      (is-equal nil (tv:objet-le-plus-proche nil "ABSENT" '(0.0 0.0)) nil))))

;;; ------------------------------------------------------------------
;;; Poignées et présélection
;;; ------------------------------------------------------------------

(deftest
  "tv:poignees : bloc et attributs (justification à gauche et centrée)"
  (function
    (lambda (/ p)
      (tvt-dessin-pret)
      (setq p (tv:poignees (tvt-handle-insert "A1")))
      (is-equal '("bloc" "attribut" "attribut") (mapcar 'car p) nil)
      (is (tvt-point-approx '(10.0 20.0 0.0) (tv:poignee (tvt-handle-insert "A1") "bloc" "tvb") 1.0e-9) nil)
      ;; NOM justifié à gauche : point 10.
      (is (tvt-point-approx '(11.0 21.0 0.0) (tv:poignee (tvt-handle-insert "A1") "attribut" "NOM") 1.0e-9) nil)
      ;; UUID centré : point d'alignement 11.
      (is (tvt-point-approx '(10.0 18.0 0.0) (tv:poignee (tvt-handle-insert "A1") "attribut" "UUID") 1.0e-9) nil)
      (is-equal nil (tv:poignee (tvt-handle-insert "A1") "parametre" "Distance") nil))))

(deftest
  "tv:poignees : bloc tourné et mis à l'échelle"
  (function
    (lambda (/ h)
      (tvt-dessin-pret)
      (setq h (tvt-handle-insert "Aé2"))
      (is (tvt-point-approx '(100.0 50.0 0.0) (tv:poignee h "bloc" "TVB") 1.0e-9) nil)
      (is (tvt-point-approx '(98.0 52.0 0.0) (tv:poignee h "attribut" "NOM") 1.0e-9) nil)
      (is (tvt-point-approx '(104.0 50.0 0.0) (tv:poignee h "attribut" "UUID") 1.0e-9) nil))))

(deftest
  "tv--bloc->scg applique échelle, rotation et translation de l'INSERT"
  (function
    (lambda ()
      (is (tvt-point-approx
            '(98.0 52.0 0.0)
            (tv--bloc->scg '(1.0 1.0 0.0)
                           (list '(10 100.0 50.0 0.0) '(41 . 2.0) '(42 . 2.0) '(43 . 2.0)
                                 (cons 50 (/ pi 2.0)) '(210 0.0 0.0 1.0))
                           '(0.0 0.0 0.0))
            1.0e-9)
          nil))))

(deftest
  "tv--poignee-lineaire : extrémité recalculée par la valeur courante"
  (function
    (lambda (/ noeud)
      (setq noeud '((0 . "BLOCKLINEARPARAMETER") (1010 0.0 0.0 0.0) (1011 30.0 0.0 0.0)))
      (is (tvt-point-approx '(36.0 0.0 0.0) (tv--poignee-lineaire noeud '(30.0 0.0 0.0) 36.0) 1.0e-9) nil)
      (is (tvt-point-approx '(0.0 0.0 0.0) (tv--poignee-lineaire noeud '(0.0 0.0 0.0) 36.0) 1.0e-9)
          "poignée de base inchangée")
      (is (tvt-point-approx '(30.0 0.0 0.0) (tv--poignee-lineaire noeud '(30.0 0.0 0.0) nil) 1.0e-9)
          "valeur inconnue"))))

(deftest
  "tv:preselectionner pose la présélection"
  (function
    (lambda (/ n)
      (tvt-dessin-pret)
      (setq n (tv:preselectionner (list (tvt-handle-insert "A1") (tvt-handle-insert "Aé2"))))
      (is-equal 2 n nil)
      (is-equal 2 (sslength (cadr (ssgetfirst))) nil)
      (is-equal 1 (tv:preselectionner (tvt-handle-insert "A1")) "désignation seule"))))

(deftest
  "tv--maintenant-ms : base au tableau noir, croissant, nouvelle base si MILLISECS reboucle"
  (function
    (lambda (/ t1 t2)
      (setq t1 (tv--maintenant-ms))
      (setq t2 (tv--maintenant-ms))
      (is (>= t2 t1) "croissant")
      (is (numberp (vl-bb-ref '*tv-horloge-ms*)) "base au tableau noir")
      ;; MILLISECS inférieur à la base : rebouclage simulé.
      (vl-bb-set '*tv-horloge-ms* (+ (getvar "MILLISECS") 1000000))
      (setq t1 (tv--maintenant-ms))
      (is (< (abs (- t1 (tv--date-ms))) 2000.0) "nouvelle base proche de DATE")
      (is (<= (vl-bb-ref '*tv-horloge-ms*) (getvar "MILLISECS")) "base remise à MILLISECS"))))

(defun tvt-compter-apparitions (chemin / ligne n)
  (setq n 0)
  (foreach ligne (tv--lire-lignes chemin)
    (if (or (vl-string-search "\tDOC-CREE\t" ligne)
            (vl-string-search "\tDOC-OUVERT\t" ligne))
      (setq n (1+ n))))
  n)

(deftest
  "réacteurs de documents : DOC-CREE une seule fois, même sans :vlr-documentCreated"
  (function
    (lambda (/ travail journal doc)
      (setq travail (tvt-travail "apparitions"))
      (setq journal (strcat travail "/sonde/journal.txt"))
      (vl-file-delete journal)
      (tv:installer travail)
      (setq doc (tv--document-actif))
      (is (member (tv--cle-document doc) (tv--documents-vus)) "document ouvert à l'installation : vu")
      (tv--cb-doc-active nil (list doc))
      (is-equal 0 (tvt-compter-apparitions journal) "déjà vu : pas de DOC-CREE")
      ;; Document inconnu (AutoCAD : pas de :vlr-documentCreated).
      (vl-bb-set '*tv-documents-vus* nil)
      (tv--cb-doc-active nil (list doc))
      (is-equal 1 (tvt-compter-apparitions journal) "premier DOC-ACTIVE : DOC-CREE")
      (tv--cb-doc-active nil (list doc))
      (tv--cb-doc-cree nil (list doc))
      (is-equal 1 (tvt-compter-apparitions journal) "une seule fois")
      ;; BricsCAD : :vlr-documentCreated avant :vlr-documentBecameCurrent.
      (tv--cb-doc-ferme nil (list doc))
      (is (not (member (tv--cle-document doc) (tv--documents-vus))) "oublié à la fermeture")
      (tv--cb-doc-cree nil (list doc))
      (tv--cb-doc-active nil (list doc))
      (is-equal 2 (tvt-compter-apparitions journal) "créé puis activé : une ligne de plus")
      (tv:installer travail))))

(deftest
  "tv--chemin-plein : un FullName sans dossier désigne un document jamais enregistré"
  (function
    (lambda ()
      (is-equal "" (tv--chemin-plein "") "AutoCAD : vide")
      (is-equal "" (tv--chemin-plein "Dessin2.dwg") "BricsCAD : nom seul")
      (is-equal "" (tv--chemin-plein nil) "absent")
      (is-equal "C:/d/a.dwg" (tv--chemin-plein "C:\\d\\a.dwg") "barres inverses normalisées")
      (is-equal "C:/d/a.dxf" (tv--chemin-plein "C:/d/a.dxf") "barres obliques"))))

;;; ------------------------------------------------------------------
;;; Désignations du scénario et fonctions écran du pilote
;;; ------------------------------------------------------------------

(deftest
  "tv:resoudre : désignations du scénario (handle, uuid, bloc, objet-proche, dernier)"
  (function
    (lambda (/ h r)
      (tvt-dessin-pret)
      (setq h (tvt-handle-insert "A1"))
      (is-equal h (tv--valeur "handle" (tv:resoudre '(bloc "TVB" "NOM" "A1"))) "bloc et attribut")
      (is-equal h (tv--valeur "handle" (tv:resoudre '(bloc "TVB"))) "premier bloc du nom")
      (is-equal h (tv--valeur "handle" (tv:resoudre (list 'handle h))) "handle")
      (setq r (tv:resoudre '(uuid "uuid-xdata-ligne")))
      (is-equal "LINE" (tv--valeur "type" r) "uuid")
      (setq r (tv:resoudre '(objet-proche (5 -29) "L2")))
      (is (tvt-point-approx '(0.0 -30.0 0.0) (tv--valeur "insertion" r) 1.0e-9) "objet-proche sur un calque")
      (setq r (tv:resoudre '(objet-proche (100 50))))
      (is-equal "INSERT" (tv--valeur "type" r) "objet-proche, tout calque")
      (is-equal (cdr (assoc 5 (entget (entlast)))) (tv--valeur "handle" (tv:resoudre '(dernier))) "dernier")
      (is-equal h (tv--valeur "handle" (tv:objet '(bloc "TVB" "NOM" "A1"))) "tv:objet")
      (is-equal nil (tv:resoudre '(handle "FFFFF")) "handle absent")
      (is-equal nil (tv:resoudre '(bloc "ABSENT")) "bloc absent")
      (is-equal nil (tv:resoudre '(inconnu 1)) "désignation invalide")
      (signals-error (function (lambda () (tv:objet '(bloc "ABSENT")))) nil))))

(deftest
  "tv:preselectionner et tv:poignee acceptent les désignations du scénario"
  (function
    (lambda ()
      (tvt-dessin-pret)
      (is-equal 2 (tv:preselectionner '((bloc "TVB" "NOM" "A1") (uuid "uuid-xdata-ligne"))) nil)
      (is-equal 1 (tv:preselectionner '(bloc "TVB")) "désignation seule")
      (is (tvt-point-approx '(100.0 50.0 0.0) (tv:poignee '(bloc "TVB" "NOM" "Aé2") "insertion" nil) 1.0e-9)
          "insertion d'un bloc")
      (is (tvt-point-approx '(98.0 52.0 0.0) (tv:poignee '(bloc "TVB" "NOM" "Aé2") "attribut" "NOM") 1.0e-9)
          "attribut")
      (is (tvt-point-approx '(0.0 -10.0 0.0) (tv:poignee '(uuid "uuid-xdata-ligne") "insertion" nil) 1.0e-9)
          "insertion d'une ligne")
      (is-equal nil (tv:poignee '(bloc "TVB" "NOM" "A1") "parametre" "Distance") nil))))

(deftest
  "tv--point-a-cliquer : milieu d'une courbe, centre de la boîte d'un bloc"
  (function
    (lambda (/ d boite)
      (tvt-dessin-pret)
      (setq d (tv--designer '(uuid "uuid-xdata-ligne")))
      (is (tvt-point-approx '(5.0 -10.0 0.0) (tv--point-a-cliquer (cadr d)) 1.0e-9) "ligne")
      (setq d (tv--designer '(bloc "TVB" "NOM" "A1")))
      (setq boite (tv--boite (cadr d)))
      (is (tvt-point-approx (mapcar '(lambda (tvt-a tvt-b) (/ (+ tvt-a tvt-b) 2.0)) (car boite) (cadr boite))
                            (tv--point-a-cliquer (cadr d))
                            1.0e-9)
          "bloc"))))

(deftest
  "tv:ecran-poignee refuse une forme invalide ou une poignée absente"
  (function
    (lambda ()
      (tvt-dessin-pret)
      (signals-error (function (lambda () (tv:ecran-poignee '(bloc "TVB")))) "pas une poignée")
      (signals-error (function (lambda () (tv:ecran-poignee '(poignee (bloc "TVB") "attribut" "ABSENT"))))
                     "poignée absente")
      (signals-error (function (lambda () (tv:ecran-objet '(bloc "ABSENT")))) "objet absent"))))

(deftest
  "TVSONDE évalue telle quelle une requête du pilote (tv:repondre n 'FORME)"
  (function
    (lambda (/ travail requetes f)
      (setq travail (tvt-travail "requetes-pilote"))
      (tv:installer travail)
      (setq requetes (strcat travail "/sonde/requetes"))
      (tv--creer-repertoire requetes)
      (setq f (open (strcat requetes "/12.lsp") "w"))
      (write-line "(tv:repondre 12 '(+ 40 2))" f)
      (close f)
      (setq f (open (strcat requetes "/13.lsp") "w"))
      (write-line "(tv:repondre 13 '(tv--valeur \"type\" (tv:resoudre '(bloc \"TVB\"))))" f)
      (close f)
      (C:TVSONDE)
      (is-equal '("OK" "42") (tv--lire-lignes (strcat travail "/sonde/resultats/12.txt")) nil)
      (is-equal '("OK" "\"INSERT\"") (tv--lire-lignes (strcat travail "/sonde/resultats/13.txt")) nil)
      (tv:desinstaller))))

;;; ------------------------------------------------------------------
;;; Vérifications autolisp-test
;;; ------------------------------------------------------------------

;; Suite cible de tv:verifier (jamais lancée par run-tests.lsp).
(defsuite "tvt-cible")
(in-suite "tvt-cible")
(deftest "passe" (function (lambda () (is t nil))))
(deftest "echoue" (function (lambda () (is nil "raison de l'échec"))))
(deftest "omis" (function (lambda () (skip-test "pas ici"))))
(in-suite "autolisp-validation")

(deftest
  "tv:verifier exécute une suite ou un test sans JUnit"
  (function
    (lambda (/ r)
      (setq r (tv:verifier "tvt-cible"))
      (is-equal '("echec" 3 1 1 0 1) (reverse (cdr (reverse r))) nil)
      (is-equal '("tvt-cible" "passe" "ok" nil) (car (last r)) nil)
      (is-equal "echec" (caddr (cadr (last r))) nil)
      (is (wcmatch (cadddr (cadr (last r))) "*raison de l'échec*") nil)
      (setq r (tv:verifier "tvt-cible/passe"))
      (is-equal '("reussi" 1 1 0 0 0) (reverse (cdr (reverse r))) nil)
      (signals-error (function (lambda () (tv:verifier "absente"))) nil)
      (signals-error (function (lambda () (tv:verifier "tvt-cible/absent"))) nil))))

;;; ------------------------------------------------------------------
;;; Enregistrement DXF
;;; ------------------------------------------------------------------

(deftest
  "tv:enregistrer-dxf écrit un DXF complet et renomme le document"
  (function
    (lambda (/ chemin)
      (tvt-dessin-pret)
      (tv--creer-repertoire (tvt-travail "dxf"))
      (setq chemin (tvt-travail "dxf/blocs-attributs.dxf"))
      (is-equal chemin (tv:enregistrer-dxf nil chemin) nil)
      (is (tv--dxf-complet-p chemin) "EOF final")
      (is-equal "blocs-attributs.dxf" (getvar "DWGNAME") "document renommé")
      (is-equal "blocs-attributs.dxf" (cadr (assoc "document" (tv:etat))) nil)
      (signals-error (function (lambda ()
                                 (setq *tv:version-dxf* "1999")
                                 (tv:enregistrer-dxf nil (tvt-travail "dxf/x.dxf"))))
                     nil)
      (setq *tv:version-dxf* "2018"))))
