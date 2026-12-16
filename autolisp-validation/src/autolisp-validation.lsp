;;; autolisp-validation.lsp --- Sonde des tests de validation EPURE+GUI
;;;
;;; La sonde est le code AutoLISP que les tests de validation (tests de
;;; non-régression pilotés par l'interface de la CAO) chargent dans
;;; l'image Lisp de la CAO. Elle est PASSIVE : rien ne tourne entre deux
;;; requêtes.
;;;
;;;   - elle observe la CAO par des réacteurs qui écrivent un journal
;;;     (TRAVAIL/sonde/journal.txt) ;
;;;   - elle répond à des requêtes (TRAVAIL/sonde/resultats/<n>.txt) :
;;;     état, documents, résolution d'objets, coordonnées écran, poignées,
;;;     présélection, vérifications autolisp-test, enregistrement DXF.
;;;
;;; Les formats du journal et des résultats sont fixés par le chapitre
;;; « Contrats d'interface » de la conception des tests de validation
;;; (run-forest-run, tests-validation-epure-gui/doc/). Ne pas les changer
;;; sans changer ce contrat.
;;;
;;; Le fichier est unique pour pouvoir être chargé par vl-load-all dans
;;; tous les documents, y compris ceux créés ou ouverts après coup.
;;;
;;; Préfixes : tv: pour les fonctions publiques, tv-- pour les fonctions
;;; internes. Toutes les valeurs rendues par les fonctions publiques sont
;;; des données simples (chaînes, nombres, listes) : jamais de nom
;;; d'entité ni d'objet VLA, que le scénario ne saurait pas relire.

(vl-load-com)

;;; ------------------------------------------------------------------
;;; Version et paramètres
;;; ------------------------------------------------------------------

;; Version de la sonde : celle d'outils-autolisp (fichier VERSION à la
;; racine du dépôt), vérifiée par scripts/check-version-coherence.sh.
(setq *tv:version* "1.13.0")

;; Version des DXF écrits par tv:enregistrer-dxf : la plus récente écrite
;; par les deux CAO (AutoCAD 2018+ et BricsCAD V18+), soit le format
;; AutoCAD 2018 (AC1032), en UTF-8.
(if (not (boundp '*tv:version-dxf*))
  (setq *tv:version-dxf* "2018"))

;; Applications de données étendues (xdata) où chercher l'UUID d'un objet
;; (tv:objet-par-uuid), et étiquettes d'attribut qui portent un UUID.
(if (not (boundp '*tv:applis-uuid*))
  (setq *tv:applis-uuid* (list "SCHMSPLUS")))
(if (not (boundp '*tv:etiquettes-uuid*))
  (setq *tv:etiquettes-uuid* (list "UUID")))

;; Hauteur minimale de la vue après tv:zoom-objet (unités du dessin),
;; pour un objet de taille nulle (point, texte vide).
(if (not (boundp '*tv:hauteur-zoom-minimale*))
  (setq *tv:hauteur-zoom-minimale* 1.0))

;; Marge du zoom de tv:ecran-objet et tv:ecran-poignee : part de la vue
;; laissée libre de chaque côté de l'objet, dans [0, 0.5[.
(if (not (boundp '*tv:marge-zoom*))
  (setq *tv:marge-zoom* 0.25))

;; Fenêtre de dédoublonnage du journal, en millisecondes : deux lignes
;; identiques (type et champs) à moins de ce délai ne sont écrites qu'une
;; fois (réacteurs notifiés dans plusieurs espaces de noms).
(if (not (boundp '*tv:fenetre-doublons*))
  (setq *tv:fenetre-doublons* 100.0))

;; Étiquette des réacteurs de la sonde (vlr-data), pour les retrouver et
;; rendre l'installation idempotente.
(setq *tv--etiquette-reacteurs* (list "autolisp-validation"))

;;; ------------------------------------------------------------------
;;; Utilitaires
;;; ------------------------------------------------------------------

(defun tv--erreur (msg)
  (error (strcat "autolisp-validation: " msg)))

(defun tv--vrai-p (v)
  ;; Booléen ActiveX ou Lisp -> T / nil.
  (and v (not (equal v :vlax-false)) (not (equal v 0))))

(defun tv--essayer (fn args / r)
  ;; Appelle FN sur ARGS ; nil en cas d'erreur.
  (setq r (vl-catch-all-apply fn args))
  (if (vl-catch-all-error-p r) nil r))

(defun tv--cao ()
  ;; "autocad", "bricscad" ou "clautolisp" (ou "inconnue").
  (cond
    ((wcmatch (strcase (vl-princ-to-string (getvar "PRODUCT"))) "*CLAUTOLISP*") "clautolisp")
    ((wcmatch (strcase (vl-princ-to-string (getvar "ACADVER"))) "*BRICSCAD*") "bricscad")
    ((wcmatch (strcase (vl-princ-to-string (getvar "PRODUCT"))) "*BRICSCAD*") "bricscad")
    ((wcmatch (strcase (vl-princ-to-string (getvar "PRODUCT"))) "*AUTOCAD*") "autocad")
    (t "inconnue")))

(defun tv--windows-p (/ plateforme)
  (setq plateforme (strcase (vl-princ-to-string (getvar "PLATFORM"))))
  (or (wcmatch plateforme "*WINDOWS*,*MICROSOFT*,*NT*")
      (and (not (wcmatch plateforme "*MAC*,*LINUX*,*DARWIN*,*CLAUTOLISP*"))
           (/= (tv--cao) "clautolisp"))))

(defun tv--remplacer (chaine motif remplacement / pos)
  ;; Remplace toutes les occurrences de MOTIF dans CHAINE.
  (setq pos (vl-string-search motif chaine))
  (while pos
    (setq chaine (strcat (substr chaine 1 pos)
                         remplacement
                         (substr chaine (+ pos 1 (strlen motif)))))
    (setq pos (vl-string-search motif chaine (+ pos (strlen remplacement)))))
  chaine)

(defun tv--chemin (chemin)
  ;; Chemin normalisé : séparateurs "/", sans "/" final.
  (setq chemin (tv--remplacer chemin "\\" "/"))
  (while (and (> (strlen chemin) 1)
              (= (substr chemin (strlen chemin)) "/"))
    (setq chemin (substr chemin 1 (1- (strlen chemin)))))
  chemin)

(defun tv--joindre (repertoire nom)
  (strcat (tv--chemin repertoire) "/" nom))

(defun tv--creer-repertoire (chemin / parent)
  ;; Crée CHEMIN et ses parents absents ; T si le répertoire existe à la fin.
  (setq chemin (tv--chemin chemin))
  (cond
    ((vl-file-directory-p chemin) t)
    (t
     (setq parent (vl-filename-directory chemin))
     (if (and parent (/= parent "") (/= (tv--chemin parent) chemin))
       (tv--creer-repertoire parent))
     (vl-mkdir chemin)
     (vl-file-directory-p chemin))))

(defun tv--ascii-p (chaine / i n ok)
  (setq i 1
        n (strlen chaine)
        ok t)
  (while (and ok (<= i n))
    (if (> (ascii (substr chaine i 1)) 127)
      (setq ok nil))
    (setq i (1+ i)))
  ok)

;;; ------------------------------------------------------------------
;;; Écriture des fichiers en UTF-8 sans BOM
;;; ------------------------------------------------------------------
;;;
;;; L'encodage écrit par OPEN dépend du moteur (mesures de clautolisp,
;;; spécification AutoLISP, chapitre « open ») :
;;;
;;;   - AutoCAD, LISPSYS 1 ou 2 : (open f m "utf8") écrit de l'UTF-8 sans
;;;     BOM, y compris en ajout ; sans 3e argument, cp1252 ;
;;;   - AutoCAD, LISPSYS 0 : pas de 3e argument (erreur) : cp1252 ;
;;;   - BricsCAD sous Windows : "utf8" est accepté mais sans effet ; le
;;;     mode "a,ccs=UTF-8" écrit de l'UTF-8, sans BOM en ajout à un fichier
;;;     non vide, mais avec un BOM pour un fichier vide ;
;;;   - BricsCAD sous macOS/Linux : UTF-8 par défaut ;
;;;   - clautolisp : "utf8" honoré.
;;;
;;; Règle de la sonde : la PREMIÈRE ligne de chaque fichier est écrite en
;;; mode simple ("w" ou "a") et doit être ASCII (« OK », « ECHEC »,
;;; « SONDE-PRETE ») ; les lignes suivantes sont écrites en ajout, avec
;;; l'argument d'encodage propre au moteur. Aucun BOM n'est ainsi écrit.

(defun tv--ouvrir (chemin mode / cao lispsys f)
  ;; MODE : "w", "a" ou "r". Ouvre CHEMIN en UTF-8 quand le moteur le
  ;; permet (voir ci-dessus) ; mode simple sinon.
  (setq cao (tv--cao))
  (cond
    ((= cao "clautolisp")
     (setq f (tv--essayer 'open (list chemin mode "utf8"))))
    ((= cao "autocad")
     (setq lispsys (getvar "LISPSYS"))
     (if (and lispsys (/= lispsys 0))
       (setq f (tv--essayer 'open (list chemin mode "utf8")))))
    ((and (= cao "bricscad") (tv--windows-p))
     (setq f (tv--essayer 'open (list chemin (strcat mode ",ccs=UTF-8"))))))
  (if f f (open chemin mode)))

(defun tv--ecrire-lignes (f lignes / ligne)
  (foreach ligne lignes
    (write-line ligne f)))

(defun tv--ajouter-lignes (chemin lignes / f vide)
  ;; Ajoute LIGNES à la fin de CHEMIN (ouvert et fermé à chaque appel).
  (setq vide (or (not (findfile chemin))
                 (not (vl-file-size chemin))
                 (= (vl-file-size chemin) 0)))
  (if (and vide lignes (tv--ascii-p (car lignes)))
    (progn
      ;; Fichier neuf : première ligne ASCII en mode simple (pas de BOM).
      (setq f (open chemin "a"))
      (if (null f) (tv--erreur (strcat "impossible d'écrire " chemin)))
      (write-line (car lignes) f)
      (close f)
      (setq lignes (cdr lignes))))
  (if lignes
    (progn
      (setq f (tv--ouvrir chemin "a"))
      (if (null f) (tv--erreur (strcat "impossible d'écrire " chemin)))
      (tv--ecrire-lignes f lignes)
      (close f)))
  chemin)

(defun tv--ecrire-fichier (chemin lignes)
  ;; Écrit LIGNES dans CHEMIN, remplacé ; la première ligne doit être ASCII.
  (if (findfile chemin) (vl-file-delete chemin))
  (tv--ajouter-lignes chemin lignes))

(defun tv--ecrire-fichier-atomique (chemin lignes / temporaire)
  ;; Écrit dans CHEMIN.tmp puis renomme : un lecteur ne voit jamais un
  ;; CHEMIN partiel. vl-file-rename échoue si la cible existe : on la
  ;; supprime d'abord.
  (setq temporaire (strcat (vl-filename-directory chemin) "/"
                           (vl-filename-base chemin) ".tmp"))
  (tv--ecrire-fichier temporaire lignes)
  (if (findfile chemin) (vl-file-delete chemin))
  (if (not (vl-file-rename temporaire chemin))
    (tv--erreur (strcat "impossible de renommer " temporaire " en " chemin)))
  chemin)

(defun tv--lire-lignes (chemin / f ligne lignes)
  (setq f (tv--ouvrir chemin "r"))
  (if (null f) (tv--erreur (strcat "impossible de lire " chemin)))
  (while (setq ligne (read-line f))
    (setq lignes (cons ligne lignes)))
  (close f)
  (reverse lignes))

;;; ------------------------------------------------------------------
;;; Impression des valeurs (résultats des requêtes)
;;; ------------------------------------------------------------------
;;;
;;; prin1 n'imprime les réels qu'avec 6 chiffres significatifs sous
;;; AutoCAD : une coordonnée relue par le scénario serait tronquée. Les
;;; réels sont donc imprimés en pleine précision, et le reste comme prin1.

(defun tv--sans-zeros (chaine / point)
  ;; "10.5000" -> "10.5" ; "10.0000" -> "10.0".
  (setq point (vl-string-search "." chaine))
  (if (and point (not (vl-string-search "E" (strcase chaine))))
    (progn
      (while (and (= (substr chaine (strlen chaine)) "0")
                  (> (strlen chaine) (+ point 2)))
        (setq chaine (substr chaine 1 (1- (strlen chaine)))))))
  chaine)

(defun tv--reel->chaine (x / s)
  (cond
    ((= x 0.0) (setq s "0.0"))
    ((or (< (abs x) 1.0e-4) (>= (abs x) 1.0e15))
     (setq s (rtos x 1 16)))
    (t
     (setq s (tv--sans-zeros (rtos x 2 16)))))
  ;; Garder un réel lisible comme réel (DIMZIN peut supprimer le point).
  (if (and (not (vl-string-search "." s))
           (not (vl-string-search "E" (strcase s))))
    (setq s (strcat s ".0")))
  s)

;|
  @Global
  Imprime VALEUR comme prin1, mais avec les réels en pleine précision.
  @Param valeur any: donnée à imprimer.
  @Returns string: représentation relisible par read.
|;
(defun tv:imprimer (valeur / morceaux reste)
  (cond
    ((null valeur) "nil")
    ((= (type valeur) 'REAL) (tv--reel->chaine valeur))
    ((= (type valeur) 'LIST)
     (setq morceaux nil
           reste valeur)
     (while (vl-consp reste)
       (setq morceaux (cons (tv:imprimer (car reste)) morceaux))
       (setq reste (cdr reste)))
     (if reste
       (setq morceaux (cons (strcat ". " (tv:imprimer reste)) morceaux)))
     (strcat "("
             (if morceaux
               (apply 'strcat
                      (cons (car (reverse morceaux))
                            (mapcar '(lambda (tv--m) (strcat " " tv--m))
                                    (cdr (reverse morceaux)))))
               "")
             ")"))
    (t (vl-prin1-to-string valeur))))

;;; ------------------------------------------------------------------
;;; État partagé entre documents (tableau noir)
;;; ------------------------------------------------------------------
;;;
;;; Sous AutoCAD, chaque document a son propre espace de noms Lisp : une
;;; variable posée dans un document n'existe pas dans les autres. L'état
;;; partagé passe donc par le tableau noir (vl-bb-set / vl-bb-ref).

;|
  @Global
  Répertoire de travail du cas, posé par tv:installer (tableau noir).
  @Returns string: chemin, ou nil si la sonde n'est pas installée.
|;
(defun tv:travail ()
  (vl-bb-ref '*tv-travail*))

(defun tv--repertoire-sonde ()
  (if (tv:travail) (tv--joindre (tv:travail) "sonde")))

(defun tv--repertoire-resultats ()
  (if (tv:travail) (tv--joindre (tv--repertoire-sonde) "resultats")))

(defun tv--chemin-journal ()
  (if (tv:travail) (tv--joindre (tv--repertoire-sonde) "journal.txt")))

;;; ------------------------------------------------------------------
;;; Journal
;;; ------------------------------------------------------------------
;;;
;;; Un événement par ligne : horodatage<TAB>TYPE<TAB>champ. L'horodatage
;;; est l'heure locale (DATE) en millisecondes depuis le 1er janvier 1970.

(defun tv--date-ms ()
  ;; Heure locale en millisecondes depuis 1970, par DATE (jour julien).
  (* (- (getvar "DATE") 2440587.5) 86400000.0))

(defun tv--maintenant-ms (/ ms base-date base-ms)
  ;; DATE n'a que la seconde sous AutoCAD 2022 (mesuré) ; MILLISECS a la
  ;; milliseconde mais compte depuis le démarrage du système. Horodatage :
  ;; DATE lu une fois, plus l'écart de MILLISECS depuis cette lecture. La
  ;; base est au tableau noir, commune à tous les documents : l'ordre des
  ;; horodatages suit celui des événements. Nouvelle base si MILLISECS a
  ;; rebouclé (entier 32 bits) ou faute de MILLISECS.
  (setq ms (getvar "MILLISECS"))
  (if (not (numberp ms))
    (tv--date-ms)
    (progn
      (setq base-date (vl-bb-ref '*tv-horloge-date*)
            base-ms (vl-bb-ref '*tv-horloge-ms*))
      (if (or (not (numberp base-date))
              (not (numberp base-ms))
              (< ms base-ms))
        (progn
          (setq base-date (tv--date-ms)
                base-ms ms)
          (vl-bb-set '*tv-horloge-date* base-date)
          (vl-bb-set '*tv-horloge-ms* base-ms)))
      (+ base-date (- ms base-ms)))))

(defun tv--nettoyer-champ (chaine)
  ;; Un champ ne doit contenir ni tabulation ni fin de ligne.
  (setq chaine (vl-princ-to-string chaine))
  (setq chaine (tv--remplacer chaine "\t" " "))
  (setq chaine (tv--remplacer chaine "\r" " "))
  (tv--remplacer chaine "\n" " "))

(defun tv--ligne-journal (ms type-evenement champ)
  (strcat (rtos ms 2 0) "\t" type-evenement "\t" (tv--nettoyer-champ champ)))

(defun tv--journaliser (type-evenement champ / chemin ms cle derniere)
  ;; Ajoute un événement au journal ; ignore les doublons immédiats.
  (setq chemin (tv--chemin-journal))
  (if chemin
    (progn
      (setq ms (tv--maintenant-ms))
      ;; La clé porte le chemin du journal : deux installations successives
      ;; (deux cas) ne se masquent pas.
      (setq cle (strcat chemin "\t" type-evenement "\t" (tv--nettoyer-champ champ)))
      (setq derniere (vl-bb-ref '*tv-derniere-ligne*))
      (if (not (and derniere
                    (= (car derniere) cle)
                    (< (abs (- ms (cadr derniere))) *tv:fenetre-doublons*)))
        (progn
          (vl-bb-set '*tv-derniere-ligne* (list cle ms))
          (tv--ajouter-lignes chemin (list (tv--ligne-journal ms type-evenement champ)))))))
  type-evenement)

(defun tv--journaliser-sans-erreur (type-evenement champ)
  ;; Pour les réacteurs : aucune erreur ne doit remonter à la CAO.
  (vl-catch-all-apply 'tv--journaliser (list type-evenement champ))
  nil)

;|
  @Global
  Ajoute un événement au journal de la sonde (marqueur de scénario).
  @Param type-evenement string: type de l'événement (sans tabulation).
  @Param champ string: champ de l'événement.
  @Returns string: le type écrit.
|;
(defun tv:journaliser (type-evenement champ)
  (if (null (tv:travail)) (tv--erreur "sonde non installée (tv:installer)"))
  (tv--journaliser type-evenement champ))

;;; ------------------------------------------------------------------
;;; Documents
;;; ------------------------------------------------------------------

(defun tv--acad () (vlax-get-acad-object))

(defun tv--document-actif ()
  (vla-get-activedocument (tv--acad)))

(defun tv--liste-documents (/ docs d)
  (setq docs nil)
  (vlax-for d (vla-get-documents (tv--acad))
    (setq docs (cons d docs)))
  (reverse docs))

(defun tv--nom-document (doc)
  (vl-princ-to-string (vla-get-name doc)))

(defun tv--chemin-plein (plein)
  ;; FullName -> chemin normalisé, ou "" pour un document jamais
  ;; enregistré : AutoCAD donne alors "", BricsCAD le seul nom
  ;; (« Dessin2.dwg »), sans dossier.
  (if (and (= (type plein) 'STR)
           (or (vl-string-search "/" plein) (vl-string-search "\\" plein)))
    (tv--chemin plein)
    ""))

(defun tv--chemin-document (doc)
  ;; Chemin complet du document, ou "" s'il n'a jamais été enregistré.
  (tv--chemin-plein (tv--essayer 'vla-get-fullname (list doc))))

(defun tv--chemin-ou-nom (doc / chemin)
  (setq chemin (tv--chemin-document doc))
  (if (/= chemin "") chemin (tv--nom-document doc)))

(defun tv--document-actif-p (doc)
  (or (tv--vrai-p (tv--essayer 'vla-get-active (list doc)))
      (= (strcase (tv--nom-document doc))
         (strcase (tv--nom-document (tv--document-actif))))))

(defun tv--document (designation / trouve doc cle)
  ;; DESIGNATION : nil (document actif), objet document, nom, chemin
  ;; complet ou motif wcmatch du nom. Erreur si aucun document ne convient.
  (cond
    ((null designation) (tv--document-actif))
    ((= (type designation) 'VLA-OBJECT) designation)
    ((= (type designation) 'STR)
     (setq cle (strcase (tv--chemin designation)))
     (foreach doc (tv--liste-documents)
       (if (and (null trouve)
                (or (= cle (strcase (tv--nom-document doc)))
                    (= cle (strcase (tv--chemin-document doc)))
                    (wcmatch (strcase (tv--nom-document doc)) cle)))
         (setq trouve doc)))
     (if (null trouve) (tv--erreur (strcat "document introuvable : " designation)))
     trouve)
    (t (tv--erreur (strcat "désignation de document invalide : " (vl-prin1-to-string designation))))))

;|
  @Global
  Liste des documents ouverts, par la collection Documents.
  @Returns list: ((nom chemin actif lecture-seule) ...), actif et
    lecture-seule valant 1 ou 0, chemin "" pour un document jamais enregistré.
|;
(defun tv:documents (/ doc resultat)
  (foreach doc (tv--liste-documents)
    (setq resultat
           (cons (list (tv--nom-document doc)
                       (tv--chemin-document doc)
                       (if (tv--document-actif-p doc) 1 0)
                       (if (tv--vrai-p (tv--essayer 'vla-get-readonly (list doc))) 1 0))
                 resultat)))
  (reverse resultat))

;|
  @Global
  État de la CAO, pour savoir si elle est au repos et sur quel document.
  @Returns list: (("cmdactive" n) ("document" nom) ("chemin" chemin)
    ("documents" n) ("dwgname" nom) ("dbmod" n) ("acadver" v)
    ("produit" p) ("cao" "autocad"|"bricscad"|"clautolisp") ("sonde" version)).
|;
(defun tv:etat (/ actif)
  (setq actif (tv--document-actif))
  (list (list "cmdactive" (getvar "CMDACTIVE"))
        (list "document" (tv--nom-document actif))
        (list "chemin" (tv--chemin-document actif))
        (list "documents" (length (tv--liste-documents)))
        (list "dwgname" (getvar "DWGNAME"))
        (list "dbmod" (getvar "DBMOD"))
        (list "acadver" (vl-princ-to-string (getvar "ACADVER")))
        (list "produit" (vl-princ-to-string (getvar "PRODUCT")))
        (list "cao" (tv--cao))
        (list "sonde" *tv:version*)))

;;; ------------------------------------------------------------------
;;; Réacteurs
;;; ------------------------------------------------------------------
;;;
;;; Les rappels ne changent rien à la CAO ni à l'application : aucune
;;; sortie sur la ligne de commande, aucune erreur propagée, aucune
;;; modification de *error*. Ils sont installés dans l'espace de noms du
;;; document courant ; sous AutoCAD, un rappel n'est notifié que lorsque
;;; son document est actif (notification par défaut), et chaque document
;;; a ses propres réacteurs (installés au chargement de la sonde dans ce
;;; document, voir la fin de ce fichier).

(defun tv--nom-commande (args)
  (if (and args (car args)) (vl-princ-to-string (car args)) "?"))

(defun tv--cb-cmd-debut (reacteur args)
  (tv--journaliser-sans-erreur "CMD-DEBUT" (tv--nom-commande args)))

(defun tv--cb-cmd-fin (reacteur args)
  (tv--journaliser-sans-erreur "CMD-FIN" (tv--nom-commande args)))

(defun tv--cb-cmd-annulee (reacteur args)
  (tv--journaliser-sans-erreur "CMD-ANNULEE" (tv--nom-commande args)))

(defun tv--cb-cmd-echec (reacteur args)
  (tv--journaliser-sans-erreur "CMD-ECHEC" (tv--nom-commande args)))

(defun tv--cb-lisp-annule (reacteur args)
  ;; Le réacteur Lisp ne transmet pas le message de l'erreur : le lire
  ;; demanderait de remplacer *error*, ce que la sonde s'interdit. On
  ;; journalise ce qui est connu (ERRNO).
  (tv--journaliser-sans-erreur
    "LISP-ERREUR"
    (strcat "évaluation interrompue (ERRNO=" (vl-princ-to-string (getvar "ERRNO")) ")")))

(defun tv--doc-de-args (args)
  (if (and args (= (type (car args)) 'VLA-OBJECT)) (car args)))

(defun tv--cle-document (doc / cle)
  ;; Identité d'un document pour l'ensemble des documents vus : son
  ;; chemin, ou son nom s'il n'a jamais été enregistré, en majuscules.
  (setq cle (vl-catch-all-apply 'tv--chemin-ou-nom (list doc)))
  (if (= (type cle) 'STR) (strcase cle)))

(defun tv--documents-vus ()
  (vl-bb-ref '*tv-documents-vus*))

(defun tv--marquer-vu (cle)
  (if (and cle (not (member cle (tv--documents-vus))))
    (vl-bb-set '*tv-documents-vus* (cons cle (tv--documents-vus)))))

(defun tv--oublier-vu (cle)
  (if cle
    (vl-bb-set '*tv-documents-vus* (vl-remove cle (tv--documents-vus)))))

(defun tv--marquer-documents-ouverts (/ doc)
  ;; Les documents ouverts à l'installation sont réputés vus.
  (vl-bb-set '*tv-documents-vus* nil)
  (foreach doc (tv--liste-documents)
    (tv--marquer-vu (tv--cle-document doc))))

(defun tv--signaler-apparition (doc / cle chemin)
  ;; DOC-CREE ou DOC-OUVERT, une seule fois par document. Appelée par
  ;; :vlr-documentCreated et par :vlr-documentBecameCurrent : AutoCAD
  ;; 2022 ne déclenche pas le premier (mesuré, document créé par Lisp ou
  ;; par ._NEW tapé) ; BricsCAD le déclenche, avant le second.
  (setq cle (tv--cle-document doc))
  (if (and cle (not (member cle (tv--documents-vus))))
    (progn
      (tv--marquer-vu cle)
      (setq chemin (vl-catch-all-apply 'tv--chemin-document (list doc)))
      (if (and (= (type chemin) 'STR) (/= chemin ""))
        (tv--journaliser-sans-erreur "DOC-OUVERT" chemin)
        (tv--journaliser-sans-erreur
          "DOC-CREE"
          (vl-catch-all-apply 'tv--nom-document (list doc)))))))

(defun tv--cb-doc-cree (reacteur args / doc)
  (setq doc (tv--doc-de-args args))
  (if doc (vl-catch-all-apply 'tv--signaler-apparition (list doc)))
  nil)

(defun tv--cb-doc-active (reacteur args / doc)
  (setq doc (tv--doc-de-args args))
  (if doc
    (progn
      (vl-catch-all-apply 'tv--signaler-apparition (list doc))
      (tv--journaliser-sans-erreur
        "DOC-ACTIVE" (vl-catch-all-apply 'tv--chemin-ou-nom (list doc))))))

(defun tv--cb-doc-ferme (reacteur args / doc)
  (setq doc (tv--doc-de-args args))
  (if doc
    (progn
      ;; Un nom libéré peut resservir à un document créé plus tard.
      (vl-catch-all-apply 'tv--oublier-vu (list (tv--cle-document doc)))
      (tv--journaliser-sans-erreur
        "DOC-FERME" (vl-catch-all-apply 'tv--chemin-ou-nom (list doc))))))

(defun tv--cb-doc-sauve (reacteur args)
  ;; Le document enregistré change de chemin : le nouveau est déjà vu.
  (vl-catch-all-apply
    (function (lambda () (tv--marquer-vu (tv--cle-document (tv--document-actif)))))
    nil)
  (tv--journaliser-sans-erreur
    "DOC-SAUVE"
    (if (and args (= (type (car args)) 'STR))
      (tv--chemin (car args))
      (getvar "DWGNAME"))))

(defun tv--reacteurs-sonde (/ groupe r resultat)
  ;; Réacteurs de la sonde de cet espace de noms : ceux de *tv--reacteurs*
  ;; (non réinitialisée au rechargement du fichier) et, sur CAO, ceux que
  ;; vlr-reactors trouve avec l'étiquette de la sonde (vlr-data).
  ;; clautolisp 2.5.10 épuise sa mémoire sur un élément de (vlr-reactors) :
  ;; ce parcours n'y est pas fait.
  (if (boundp '*tv--reacteurs*)
    (foreach r *tv--reacteurs*
      (setq resultat (cons r resultat))))
  (if (/= (tv--cao) "clautolisp")
    (foreach groupe (vlr-reactors)
      (foreach r (cdr groupe)
        (if (and (equal (tv--essayer 'vlr-data (list r)) *tv--etiquette-reacteurs*)
                 (not (member r resultat)))
          (setq resultat (cons r resultat))))))
  resultat)

;|
  @Global
  Retire les réacteurs de la sonde de l'espace de noms courant. Le
  répertoire de travail reste au tableau noir.
  @Returns int: nombre de réacteurs retirés.
|;
(defun tv:desinstaller (/ r reacteurs)
  (setq reacteurs (tv--reacteurs-sonde))
  (foreach r reacteurs
    (vl-catch-all-apply 'vlr-remove (list r)))
  (setq *tv--reacteurs* nil)
  (length reacteurs))

(defun tv--installer-reacteurs ()
  ;; Idempotente : retire d'abord les réacteurs déjà installés ici.
  (tv:desinstaller)
  (setq *tv--reacteurs*
         (list
           (vlr-command-reactor
             *tv--etiquette-reacteurs*
             '((:vlr-commandWillStart . tv--cb-cmd-debut)
               (:vlr-commandEnded . tv--cb-cmd-fin)
               (:vlr-commandCancelled . tv--cb-cmd-annulee)
               (:vlr-commandFailed . tv--cb-cmd-echec)))
           (vlr-lisp-reactor
             *tv--etiquette-reacteurs*
             '((:vlr-lispCancelled . tv--cb-lisp-annule)))
           (vlr-docmanager-reactor
             *tv--etiquette-reacteurs*
             '((:vlr-documentCreated . tv--cb-doc-cree)
               (:vlr-documentBecameCurrent . tv--cb-doc-active)
               (:vlr-documentToBeDestroyed . tv--cb-doc-ferme)))
           (vlr-dwg-reactor
             *tv--etiquette-reacteurs*
             '((:vlr-saveComplete . tv--cb-doc-sauve)))))
  (length *tv--reacteurs*))

;;; ------------------------------------------------------------------
;;; Installation
;;; ------------------------------------------------------------------

;|
  @Global
  Installe la sonde : note le répertoire de travail du cas au tableau
  noir, crée TRAVAIL/sonde/ et TRAVAIL/sonde/resultats/, installe les
  réacteurs dans le document courant et écrit SONDE-PRETE au journal.
  Idempotente. Les documents où la sonde est chargée ensuite (vl-load-all)
  installent leurs réacteurs au chargement.
  @Param travail string: répertoire de travail du cas.
  @Returns string: le répertoire de travail, normalisé.
|;
(defun tv:installer (travail)
  (if (or (/= (type travail) 'STR) (= travail ""))
    (tv--erreur "tv:installer : répertoire de travail attendu"))
  (setq travail (tv--chemin travail))
  (if (not (tv--creer-repertoire travail))
    (tv--erreur (strcat "impossible de créer " travail)))
  (vl-bb-set '*tv-travail* travail)
  (if (not (tv--creer-repertoire (tv--repertoire-resultats)))
    (tv--erreur (strcat "impossible de créer " (tv--repertoire-resultats))))
  (tv--installer-reacteurs)
  (vl-catch-all-apply 'tv--marquer-documents-ouverts nil)
  (tv--journaliser "SONDE-PRETE" *tv:version*)
  travail)

;|
  @Global
  Charge la sonde dans tous les documents ouverts et dans ceux qui
  seront ouverts ensuite (vl-load-all). Inutile si alfe l'a déjà chargée
  ainsi.
  @Param chemin string: chemin de ce fichier (autolisp-validation.lsp).
  @Returns string: le chemin.
|;
(defun tv:charger-partout (chemin)
  (vl-bb-set '*tv-source*  (tv--chemin chemin))
  (vl-load-all chemin)
  chemin)

;;; ------------------------------------------------------------------
;;; Requêtes et résultats
;;; ------------------------------------------------------------------

(defun tv--chemin-resultat (n)
  (tv--joindre (tv--repertoire-resultats)
               (strcat (if (= (type n) 'INT) (itoa n) (vl-princ-to-string n)) ".txt")))

(defun tv--message-erreur (r / m)
  (setq m (vl-catch-all-error-message r))
  (if (and m (/= m "")) m "erreur sans message"))

;|
  @Global
  Évalue FORME et écrit le résultat de la requête N dans
  TRAVAIL/sonde/resultats/N.txt (écriture atomique) : première ligne OK
  puis la valeur imprimée, ou ECHEC puis le message d'erreur.
  @Param n int: numéro de la requête.
  @Param forme any: forme à évaluer (citée par l'appelant).
  @Returns string: chemin du fichier résultat.
|;
(defun tv:repondre (n forme / r lignes)
  (if (null (tv:travail)) (tv--erreur "sonde non installée (tv:installer)"))
  (setq r (vl-catch-all-apply 'eval (list forme)))
  (if (vl-catch-all-error-p r)
    (setq lignes (list "ECHEC" (tv--nettoyer-champ (tv--message-erreur r))))
    (progn
      (setq r (vl-catch-all-apply 'tv:imprimer (list r)))
      (if (vl-catch-all-error-p r)
        (setq lignes (list "ECHEC" (strcat "impression du résultat : " (tv--message-erreur r))))
        (setq lignes (list "OK" r)))))
  (tv--ecrire-fichier-atomique (tv--chemin-resultat n) lignes))

;; Repli sans le mode détaché d'alfe : la commande TVSONDE traite les
;; requêtes déposées dans TRAVAIL/sonde/requetes/<n>.lsp (une ou plusieurs
;; formes, évaluées en séquence ; le résultat est celui de la dernière),
;; écrit TRAVAIL/sonde/resultats/<n>.txt et supprime la requête.

(defun tv--repertoire-requetes ()
  (if (tv:travail) (tv--joindre (tv--repertoire-sonde) "requetes")))

(defun tv--numero-requete (nom / base)
  (setq base (vl-filename-base nom))
  (if (wcmatch base "#*") (atoi base)))

(defun tv--trier-numeros (numeros / resultat n petit)
  ;; Tri croissant d'entiers (sans fonction de comparaison passée).
  (while numeros
    (setq petit (car numeros))
    (foreach n numeros
      (if (< n petit) (setq petit n)))
    (setq resultat (cons petit resultat))
    (setq numeros (vl-remove petit numeros)))
  (reverse resultat))

(defun tv--lire-requete (chemin / texte ligne)
  (setq texte "")
  (foreach ligne (tv--lire-lignes chemin)
    (setq texte (strcat texte ligne "\n")))
  (read (strcat "(progn " texte "\n)")))

;|
  @Global
  Traite les requêtes en attente dans TRAVAIL/sonde/requetes/, par
  numéro croissant (repli de la commande ALFE-SERVE d'alfe).
  @Returns int: nombre de requêtes traitées.
|;
(defun tv:traiter-requetes (/ rep nom numeros n chemin forme)
  (setq rep (tv--repertoire-requetes))
  (if (and rep (vl-file-directory-p rep))
    (progn
      (foreach nom (vl-directory-files rep "*.lsp" 1)
        (setq n (tv--numero-requete nom))
        (if n (setq numeros (cons n numeros))))
      (foreach n (tv--trier-numeros numeros)
        (setq chemin (tv--joindre rep (strcat (itoa n) ".lsp")))
        (setq forme (vl-catch-all-apply 'tv--lire-requete (list chemin)))
        (if (vl-catch-all-error-p forme)
          (tv--ecrire-fichier-atomique
            (tv--chemin-resultat n)
            (list "ECHEC" (tv--nettoyer-champ
                            (strcat "lecture de la requête : " (tv--message-erreur forme)))))
          (if (and (= (length forme) 2)
                   (= (tv--verbe-designation (cadr forme)) "TV:REPONDRE"))
            ;; Requête du pilote : (tv:repondre n 'FORME), déjà complète.
            (vl-catch-all-apply 'eval (list (cadr forme)))
            (tv:repondre n forme)))
        (vl-file-delete chemin))
      (length numeros))
    0))

(defun C:TVSONDE ()
  (vl-catch-all-apply 'tv:traiter-requetes nil)
  (princ))

;;; ------------------------------------------------------------------
;;; Entités : désignation et accès
;;; ------------------------------------------------------------------
;;;
;;; Les entités sont lues par entget. Une entité d'un document qui n'est
;;; pas actif est atteinte par ActiveX (HandleToObject, ModelSpace) puis
;;; convertie en nom d'entité.

(defun tv--handle (ename) (cdr (assoc 5 (entget ename))))

(defun tv--ename-de-handle (doc handle / objet)
  (if (tv--document-actif-p doc)
    (handent handle)
    (progn
      (setq objet (tv--essayer 'vla-handletoobject (list doc handle)))
      (if objet (tv--essayer 'vlax-vla-object->ename (list objet))))))

(defun tv--valeur (cle description)
  (cadr (assoc cle description)))

(defun tv--description-p (x)
  (and (= (type x) 'LIST) (vl-consp (car x)) (assoc "handle" x)))

(defun tv--designer (objet / doc ename description)
  ;; OBJET -> (document ename). OBJET : handle (document actif), nom
  ;; d'entité, objet VLA, description rendue par une résolution, ou
  ;; désignation du scénario (voir tv--resoudre-scenario).
  (cond
    ((= (type objet) 'ENAME) (list (tv--document-actif) objet))
    ((= (type objet) 'VLA-OBJECT)
     (list (tv--document-actif) (vlax-vla-object->ename objet)))
    ((= (type objet) 'STR)
     (setq doc (tv--document-actif))
     (setq ename (tv--ename-de-handle doc objet))
     (if (null ename) (tv--erreur (strcat "objet introuvable : " objet)))
     (list doc ename))
    ((tv--description-p objet)
     (setq doc (tv--document (tv--valeur "document" objet)))
     (setq ename (tv--ename-de-handle doc (tv--valeur "handle" objet)))
     (if (null ename)
       (tv--erreur (strcat "objet introuvable : " (tv--valeur "handle" objet))))
     (list doc ename))
    ((tv--designation-scenario-p objet)
     (setq description (tv--resoudre-scenario objet))
     (if (null description)
       (tv--erreur (strcat "objet introuvable : " (vl-prin1-to-string objet))))
     (tv--designer description))
    (t (tv--erreur (strcat "désignation d'objet invalide : " (vl-prin1-to-string objet))))))

(defun tv--normale (donnees / n)
  (setq n (cdr (assoc 210 donnees)))
  (if n n (list 0.0 0.0 1.0)))

(defun tv--ocs->scg (point donnees)
  ;; Point exprimé dans le SCO de l'entité -> SCG.
  (if (equal (tv--normale donnees) (list 0.0 0.0 1.0) 1.0e-12)
    point
    (trans point (tv--normale donnees) 0)))

(defun tv--type-sco-p (type-entite)
  ;; Entités dont les points 10/11 sont exprimés dans leur SCO.
  (member type-entite '("INSERT" "TEXT" "ATTRIB" "ATTDEF" "CIRCLE" "ARC"
                        "LWPOLYLINE" "SOLID" "TRACE" "SHAPE")))

(defun tv--point-scg (code donnees / p)
  (setq p (cdr (assoc code donnees)))
  (if p
    (progn
      (if (= (length p) 2) (setq p (list (car p) (cadr p) 0.0)))
      (if (tv--type-sco-p (cdr (assoc 0 donnees)))
        (tv--ocs->scg p donnees)
        p))))

(defun tv--boite (ename / objet bas haut r)
  ;; Boîte englobante en SCG : ((xmin ymin zmin) (xmax ymax zmax)).
  (setq objet (tv--essayer 'vlax-ename->vla-object (list ename)))
  (if objet
    (progn
      (setq r (vl-catch-all-apply 'vla-getboundingbox (list objet 'bas 'haut)))
      (if (not (vl-catch-all-error-p r))
        (list (vlax-safearray->list bas) (vlax-safearray->list haut))))))

(defun tv--nom-bloc-effectif (ename donnees / objet nom)
  ;; Nom effectif d'un bloc (dynamique : celui de la définition).
  (setq objet (tv--essayer 'vlax-ename->vla-object (list ename)))
  (if objet (setq nom (tv--essayer 'vla-get-effectivename (list objet))))
  ;; Sans EffectiveName (clautolisp) : la définition dynamique d'un bloc
  ;; anonyme, lue dans la représentation de l'instance.
  (if (and (or (null nom) (= nom "") (wcmatch nom "`**"))
           (wcmatch (cdr (assoc 2 donnees)) "`**"))
    (setq nom (tv--essayer 'tv--nom-definition-dynamique (list donnees))))
  (if (and nom (/= nom "")) nom (cdr (assoc 2 donnees))))

(defun tv--nom-definition-dynamique (donnees-insert / def)
  (setq def (tv--definition-dynamique donnees-insert))
  (if def (cdr (assoc 2 (entget def)))))

(defun tv--attributs (ename / suivant donnees resultat)
  ;; ((etiquette valeur point handle) ...) des ATTRIB d'un INSERT.
  (setq suivant (entnext ename))
  (while (and suivant
              (setq donnees (entget suivant))
              (= (cdr (assoc 0 donnees)) "ATTRIB"))
    (setq resultat
           (cons (list (cdr (assoc 2 donnees))
                       (cdr (assoc 1 donnees))
                       (tv--point-attribut donnees)
                       (cdr (assoc 5 donnees)))
                 resultat))
    (setq suivant (entnext suivant)))
  (reverse resultat))

(defun tv--point-attribut (donnees / horizontal vertical)
  ;; Point de la poignée d'un ATTRIB : 10 pour un texte justifié à gauche
  ;; (72 = 0 et 74 = 0), 11 (point d'alignement) sinon.
  (setq horizontal (cdr (assoc 72 donnees))
        vertical (cdr (assoc 74 donnees)))
  (if (and (member horizontal '(nil 0)) (member vertical '(nil 0)))
    (tv--point-scg 10 donnees)
    (tv--point-scg 11 donnees)))

(defun tv--decrire (doc ename / donnees type-entite description)
  ;; Description d'une entité (voir tv:objet).
  (setq donnees (entget ename))
  (setq type-entite (cdr (assoc 0 donnees)))
  (setq description
         (list (list "document" (tv--nom-document doc))
               (list "handle" (cdr (assoc 5 donnees)))
               (list "type" type-entite)
               (list "calque" (cdr (assoc 8 donnees)))
               (list "insertion" (tv--point-scg 10 donnees))
               (list "boite" (tv--boite ename))))
  (if (= type-entite "INSERT")
    (setq description
           (append description
                   (list (list "bloc" (tv--nom-bloc-effectif ename donnees))
                         (list "attributs" (tv--attributs ename))))))
  description)

(defun tv--entites-espace-objet (doc / objet ename resultat)
  ;; Noms des entités de l'espace objet de DOC, dans l'ordre du dessin.
  (vlax-for objet (vla-get-modelspace doc)
    (setq ename (tv--essayer 'vlax-vla-object->ename (list objet)))
    (if ename (setq resultat (cons ename resultat))))
  (reverse resultat))

;;; ------------------------------------------------------------------
;;; Résolution d'objets
;;; ------------------------------------------------------------------

;|
  @Global
  Décrit un objet.
  @Param objet any: handle (document actif) ou description.
  @Returns list: (("document" nom) ("handle" h) ("type" t) ("calque" c)
    ("insertion" pt) ("boite" (pmin pmax))), plus ("bloc" nom) et
    ("attributs" ((etiquette valeur pt handle) ...)) pour un INSERT.
    Points en SCG.
|;
(defun tv:objet (objet / designe)
  (setq designe (tv--designer objet))
  (tv--decrire (car designe) (cadr designe)))

;; Désignations du langage de scénario (run-forest-run), passées citées,
;; dans le document actif :
;;
;;   (handle "2A3")                       tv:objet-par-handle
;;   (uuid "...")                         tv:objet-par-uuid
;;   (bloc "NOM")                         premier de tv:objets-par-bloc
;;   (bloc "NOM" "ATTRIBUT" "valeur")     idem, filtré par l'attribut
;;   (objet-proche (x y))                 tv:objet-le-plus-proche, tout calque
;;   (objet-proche (x y) "CALQUE")        idem, sur ce calque
;;   (dernier)                            entlast

(defun tv--verbe-designation (x)
  (if (and (= (type x) 'LIST) (= (type (car x)) 'SYM))
    (strcase (vl-symbol-name (car x)))))

(defun tv--designation-scenario-p (x)
  (member (tv--verbe-designation x)
          '("HANDLE" "UUID" "BLOC" "OBJET-PROCHE" "DERNIER")))

(defun tv--resoudre-scenario (designation / verbe args point)
  ;; DESIGNATION -> description (voir tv:objet), ou nil si introuvable.
  (setq verbe (tv--verbe-designation designation)
        args (cdr designation))
  (cond
    ((= verbe "HANDLE") (tv:objet-par-handle nil (car args)))
    ((= verbe "UUID") (tv:objet-par-uuid nil (car args)))
    ((= verbe "BLOC")
     (car (tv:objets-par-bloc nil (car args) (cadr args) (caddr args))))
    ((= verbe "OBJET-PROCHE")
     (setq point (mapcar 'float (car args)))
     (tv:objet-le-plus-proche nil (if (cadr args) (cadr args) "*") point))
    ((= verbe "DERNIER")
     (if (entlast) (tv--decrire (tv--document-actif) (entlast))))
    (t (tv--erreur (strcat "désignation inconnue : " (vl-prin1-to-string designation))))))

;|
  @Global
  Résout une désignation d'objet (forme du scénario, handle ou
  description) dans le document actif.
  @Param designation any: (handle "h"), (uuid "u"), (bloc "NOM" [etiquette
    valeur]), (objet-proche (x y) ["CALQUE"]), (dernier), handle ou
    description.
  @Returns list: description (voir tv:objet), ou nil si l'objet est
    introuvable ou la désignation invalide.
|;
(defun tv:resoudre (designation / r)
  (setq r (vl-catch-all-apply 'tv:objet (list designation)))
  (if (vl-catch-all-error-p r) nil r))

;|
  @Global
  Résout un objet par son handle.
  @Param doc any: document (nil pour l'actif, nom, chemin ou motif).
  @Param handle string: handle de l'objet.
  @Returns list: description (voir tv:objet), ou nil si absent.
|;
(defun tv:objet-par-handle (doc handle / d ename)
  (setq d (tv--document doc))
  (setq ename (tv--ename-de-handle d handle))
  (if (and ename (entget ename)) (tv--decrire d ename)))

(defun tv--uuid-xdata (donnees appli / groupe paires profondeur trouve paire)
  ;; UUID de premier niveau des xdata de APPLI : (1000 . "UUID") suivi de
  ;; (1000 . valeur), hors des listes et objets imbriqués (1002 "{" "}").
  (setq groupe (cdr (assoc -3 donnees)))
  (setq groupe (if (vl-consp groupe) (assoc appli groupe)))
  (setq paires (if (vl-consp groupe) (cdr groupe))
        profondeur 0)
  (while (and paires (null trouve))
    (setq paire (car paires))
    (cond
      ((and (= (car paire) 1002) (= (cdr paire) "{")) (setq profondeur (1+ profondeur)))
      ((and (= (car paire) 1002) (= (cdr paire) "}")) (setq profondeur (1- profondeur)))
      ((and (= profondeur 0)
            (= (car paire) 1000)
            (= (strcase (cdr paire)) "UUID")
            (cadr paires)
            (= (car (cadr paires)) 1000))
       (setq trouve (cdr (cadr paires)))))
    (setq paires (cdr paires)))
  trouve)

(defun tv--uuid-entite (ename / donnees appli trouve attribut)
  (setq donnees (entget ename *tv:applis-uuid*))
  (foreach appli *tv:applis-uuid*
    (if (null trouve) (setq trouve (tv--uuid-xdata donnees appli))))
  (if (and (null trouve) (= (cdr (assoc 0 donnees)) "INSERT"))
    (foreach attribut (tv--attributs ename)
      (if (and (null trouve)
               (member (strcase (car attribut)) (mapcar 'strcase *tv:etiquettes-uuid*)))
        (setq trouve (cadr attribut)))))
  trouve)

;|
  @Global
  Résout un objet par son UUID : champ UUID de premier niveau des xdata
  des applications *tv:applis-uuid* (SCHMS+ : SCHMSPLUS), sinon attribut
  d'étiquette parmi *tv:etiquettes-uuid*. Casse ignorée.
  @Param doc any: document (nil pour l'actif).
  @Param uuid string: UUID cherché.
  @Returns list: description (voir tv:objet), ou nil.
|;
(defun tv:objet-par-uuid (doc uuid / d ename trouve)
  (setq d (tv--document doc))
  (foreach ename (tv--entites-espace-objet d)
    (if (and (null trouve)
             (equal (strcase (vl-princ-to-string (tv--uuid-entite ename))) (strcase uuid)))
      (setq trouve ename)))
  (if trouve (tv--decrire d trouve)))

;|
  @Global
  Résout les blocs de nom NOM-BLOC (nom effectif) dont un attribut
  d'étiquette ETIQUETTE vaut VALEUR. Motifs wcmatch, casse ignorée.
  @Param doc any: document (nil pour l'actif).
  @Param nom-bloc string: nom ou motif du bloc.
  @Param etiquette string: étiquette ou motif, nil pour ne pas filtrer.
  @Param valeur string: valeur ou motif de l'attribut (si ETIQUETTE).
  @Returns list: descriptions (voir tv:objet), dans l'ordre du dessin.
|;
(defun tv:objets-par-bloc (doc nom-bloc etiquette valeur / d ename donnees attribut ok resultat)
  (setq d (tv--document doc))
  (foreach ename (tv--entites-espace-objet d)
    (setq donnees (entget ename))
    (if (and (= (cdr (assoc 0 donnees)) "INSERT")
             (wcmatch (strcase (tv--nom-bloc-effectif ename donnees)) (strcase nom-bloc)))
      (progn
        (setq ok (null etiquette))
        (if (not ok)
          (foreach attribut (tv--attributs ename)
            (if (and (wcmatch (strcase (car attribut)) (strcase etiquette))
                     (wcmatch (strcase (cadr attribut)) (strcase (if valeur valeur "*"))))
              (setq ok t))))
        (if ok (setq resultat (cons (tv--decrire d ename) resultat))))))
  (reverse resultat))

(defun tv--distance-objet (ename donnees point / objet proche)
  ;; Distance de POINT (SCG) à l'entité : point le plus proche d'une
  ;; courbe, sinon point d'insertion (10).
  (setq objet (tv--essayer 'vlax-ename->vla-object (list ename)))
  (if objet
    (setq proche (tv--essayer 'vlax-curve-getclosestpointto (list objet point))))
  (if (null proche) (setq proche (tv--point-scg 10 donnees)))
  (if proche (distance point proche)))

;|
  @Global
  Résout l'objet du calque CALQUE le plus proche de POINT.
  @Param doc any: document (nil pour l'actif).
  @Param calque string: nom ou motif du calque (casse ignorée).
  @Param point list: point en SCG.
  @Returns list: description (voir tv:objet) suivie de ("distance" d), ou nil.
|;
(defun tv:objet-le-plus-proche (doc calque point / d ename donnees dist meilleur meilleure)
  (setq d (tv--document doc))
  (if (= (length point) 2) (setq point (list (car point) (cadr point) 0.0)))
  (foreach ename (tv--entites-espace-objet d)
    (setq donnees (entget ename))
    (if (wcmatch (strcase (cond ((cdr (assoc 8 donnees))) (""))) (strcase calque))
      (progn
        (setq dist (tv--distance-objet ename donnees point))
        (if (and dist (or (null meilleure) (< dist meilleure)))
          (setq meilleur ename
                meilleure dist)))))
  (if meilleur
    (append (tv--decrire d meilleur) (list (list "distance" meilleure)))))

;;; ------------------------------------------------------------------
;;; Coordonnées écran et zoom
;;; ------------------------------------------------------------------
;;;
;;; VIEWCTR est en SCU, VIEWSIZE est la hauteur de la vue en unités du
;;; dessin, SCREENSIZE la taille du canevas en pixels (largeur hauteur).
;;; Un point du SCG passe en SCA (DCS) par trans, le centre de la vue du
;;; SCU au SCA. Le canevas a son origine en haut à gauche, y vers le bas.

;|
  @Global
  Convertit un point du SCA (DCS) en pixels du canevas, pour une vue
  donnée. Fonction pure (sans CAO).
  @Param point list: point en SCA.
  @Param centre list: centre de la vue en SCA.
  @Param hauteur real: hauteur de la vue en unités du dessin (VIEWSIZE).
  @Param taille list: (largeur hauteur) du canevas en pixels (SCREENSIZE).
  @Returns list: (x y) réels, origine en haut à gauche du canevas.
|;
(defun tv:dcs->canevas (point centre hauteur taille / echelle)
  (if (or (null hauteur) (<= hauteur 0.0))
    (tv--erreur "hauteur de vue nulle"))
  (setq echelle (/ (float (cadr taille)) hauteur))
  (list (+ (/ (float (car taille)) 2.0) (* (- (car point) (car centre)) echelle))
        (- (/ (float (cadr taille)) 2.0) (* (- (cadr point) (cadr centre)) echelle))))

(defun tv--vue-de-dessus-p (/ direction)
  (setq direction (trans (getvar "VIEWDIR") 1 0 t))
  (and (equal (car direction) 0.0 1.0e-9)
       (equal (cadr direction) 0.0 1.0e-9)
       (> (caddr direction) 0.0)))

;|
  @Global
  Convertit un point du SCG en pixels du canevas de la vue courante du
  document actif. Le scénario y ajoute l'origine de la zone de dessin à
  l'écran. Vue de dessus seulement.
  @Param point list: point en SCG.
  @Returns list: (x y) entiers, origine en haut à gauche du canevas.
|;
(defun tv:ecran (point / dcs centre canevas)
  (if (not (tv--vue-de-dessus-p))
    (tv--erreur "tv:ecran : vue 3D non prise en charge (vue de dessus seulement)"))
  (if (= (length point) 2) (setq point (list (car point) (cadr point) 0.0)))
  (setq dcs (trans point 0 2))
  (setq centre (trans (getvar "VIEWCTR") 1 2))
  (setq canevas (tv:dcs->canevas dcs centre (getvar "VIEWSIZE") (getvar "SCREENSIZE")))
  (list (fix (+ 0.5 (car canevas))) (fix (+ 0.5 (cadr canevas)))))

(defun tv--fenetre-zoom (boite marge / bas haut cx cy l h facteur)
  ;; Fenêtre (bas haut) en SCG centrée sur BOITE, élargie pour que BOITE
  ;; occupe (1 - 2 MARGE) de la vue, de hauteur au moins minimale.
  (if (or (< marge 0.0) (>= marge 0.5))
    (tv--erreur "tv:zoom-objet : MARGE attendue dans [0, 0.5["))
  (setq bas (car boite)
        haut (cadr boite))
  (setq cx (/ (+ (car bas) (car haut)) 2.0)
        cy (/ (+ (cadr bas) (cadr haut)) 2.0))
  (setq facteur (/ 1.0 (- 1.0 (* 2.0 marge))))
  (setq l (max (* (- (car haut) (car bas)) facteur) *tv:hauteur-zoom-minimale*)
        h (max (* (- (cadr haut) (cadr bas)) facteur) *tv:hauteur-zoom-minimale*))
  (list (list (- cx (/ l 2.0)) (- cy (/ h 2.0)) 0.0)
        (list (+ cx (/ l 2.0)) (+ cy (/ h 2.0)) 0.0)))

;|
  @Global
  Zoome la vue courante pour que l'objet occupe (1 - 2 MARGE) de la vue
  (dans sa plus grande dimension relative). Indépendant de l'application.
  @Param objet any: handle (document actif) ou description.
  @Param marge real: part de la vue laissée libre de chaque côté, dans [0, 0.5[.
  @Returns list: (centre-scu hauteur) de la vue obtenue (VIEWCTR VIEWSIZE).
|;
(defun tv:zoom-objet (objet marge / designe)
  (setq designe (tv--designer objet))
  (if (not (tv--document-actif-p (car designe)))
    (tv--erreur "tv:zoom-objet : l'objet n'est pas dans le document actif"))
  (tv--zoomer-boite (tv--boite-objet (cadr designe)) marge))

(defun tv--boite-objet (ename / boite)
  ;; Boîte englobante en SCG, ou boîte réduite au point d'insertion.
  (setq boite (tv--boite ename))
  (if (null boite)
    (setq boite (list (tv--point-scg 10 (entget ename))
                      (tv--point-scg 10 (entget ename)))))
  boite)

(defun tv--zoomer-boite (boite marge / fenetre r)
  ;; Zoome la vue courante sur BOITE (SCG) : (VIEWCTR VIEWSIZE).
  (setq fenetre (tv--fenetre-zoom boite (float marge)))
  (setq r (vl-catch-all-apply
            'vla-zoomwindow
            (list (tv--acad) (vlax-3d-point (car fenetre)) (vlax-3d-point (cadr fenetre)))))
  (if (vl-catch-all-error-p r)
    (command-s "_.ZOOM" "_W" (trans (car fenetre) 0 1) (trans (cadr fenetre) 0 1)))
  (list (getvar "VIEWCTR") (getvar "VIEWSIZE")))

;;; Fonctions écran du pilote (validation.ahk) : elles rendent
;;; (x y largeur hauteur), le point en pixels du canevas puis SCREENSIZE ;
;;; le pilote retrouve le canevas comme la fenêtre enfant dont la zone
;;; client a cette taille, et ajoute son origine à l'écran.

(defun tv--ecran-et-taille (point / taille)
  (setq taille (getvar "SCREENSIZE"))
  (append (tv:ecran point)
          (list (fix (+ 0.5 (car taille))) (fix (+ 0.5 (cadr taille))))))

(defun tv--etendre-boite (boite point)
  ;; Plus petite boîte contenant BOITE et POINT (SCG).
  (list (mapcar 'min (car boite) point)
        (mapcar 'max (cadr boite) point)))

(defun tv--point-a-cliquer (ename / objet debut fin point boite)
  ;; Point du SCG où un clic sélectionne l'objet : milieu (en paramètre)
  ;; d'une courbe, sinon centre de la boîte englobante, sinon point
  ;; d'insertion. Pour un bloc, le centre de la boîte peut tomber dans un
  ;; vide de sa géométrie.
  (setq objet (tv--essayer 'vlax-ename->vla-object (list ename)))
  (if objet
    (progn
      (setq debut (tv--essayer 'vlax-curve-getstartparam (list objet))
            fin (tv--essayer 'vlax-curve-getendparam (list objet)))
      (if (and (numberp debut) (numberp fin))
        (setq point (tv--essayer 'vlax-curve-getpointatparam
                                 (list objet (/ (+ debut fin) 2.0)))))))
  (if (null point)
    (progn
      (setq boite (tv--boite ename))
      (if boite
        (setq point (mapcar '(lambda (tv--a tv--b) (/ (+ tv--a tv--b) 2.0))
                            (car boite) (cadr boite))))))
  (if (null point) (setq point (tv--point-scg 10 (entget ename))))
  point)

;|
  @Global
  Pixels du canevas d'un point du monde, sans zoom (destination d'une
  poignée cliquée ou glissée, calculée avant l'activation de la poignée).
  @Param point list: (x y) ou (x y z) en SCG.
  @Returns list: (x y largeur hauteur) : le point en pixels du canevas,
    puis SCREENSIZE.
|;
(defun tv:ecran-point (point)
  (tv--ecran-et-taille (mapcar 'float point)))

;|
  @Global
  Zoome sur un objet du document actif (marge *tv:marge-zoom*), puis rend
  les pixels du canevas du point à cliquer : milieu d'une courbe, sinon
  centre de la boîte englobante, sinon point d'insertion.
  @Param designation any: désignation d'objet (voir tv:resoudre).
  @Returns list: (x y largeur hauteur), comme tv:ecran-point.
|;
(defun tv:ecran-objet (designation / designe)
  (setq designe (tv--designer designation))
  (if (not (tv--document-actif-p (car designe)))
    (tv--erreur "tv:ecran-objet : l'objet n'est pas dans le document actif"))
  (tv--zoomer-boite (tv--boite-objet (cadr designe)) *tv:marge-zoom*)
  (tv--ecran-et-taille (tv--point-a-cliquer (cadr designe))))

;|
  @Global
  Zoome sur l'objet d'une poignée (boîte étendue à la poignée), le
  présélectionne pour afficher ses poignées, puis rend les pixels du
  canevas de la poignée.
  @Param poignee list: (poignee OBJET "attribut" "NOM"),
    (poignee OBJET "insertion") ou (poignee OBJET "parametre" "NOM"), OBJET
    étant une désignation d'objet (voir tv:resoudre).
  @Returns list: (x y largeur hauteur), comme tv:ecran-point.
|;
(defun tv:ecran-poignee (poignee / designe point)
  (if (/= (tv--verbe-designation poignee) "POIGNEE")
    (tv--erreur (strcat "tv:ecran-poignee : (poignee OBJET ROLE [NOM]) attendu, reçu "
                        (vl-prin1-to-string poignee))))
  (setq designe (tv--designer (cadr poignee)))
  (if (not (tv--document-actif-p (car designe)))
    (tv--erreur "tv:ecran-poignee : l'objet n'est pas dans le document actif"))
  (setq point (tv--chercher-poignee (tv:poignees (cadr designe))
                                    (caddr poignee) (cadddr poignee)))
  (if (null point)
    (tv--erreur (strcat "poignée introuvable : " (vl-prin1-to-string poignee))))
  (tv--zoomer-boite (tv--etendre-boite (tv--boite-objet (cadr designe)) point)
                    *tv:marge-zoom*)
  (tv:preselectionner (list (cadr designe)))
  (tv--ecran-et-taille point))

;;; ------------------------------------------------------------------
;;; Poignées
;;; ------------------------------------------------------------------
;;;
;;; AutoLISP ne donne pas les points de poignée d'une entité : la sonde
;;; les calcule.
;;;
;;;   - bloc : point d'insertion de l'INSERT ;
;;;   - attribut : 10 ou 11 de l'ATTRIB selon la justification ;
;;;   - paramètre de bloc dynamique : position de la poignée dans le graphe
;;;     d'évaluation de la DÉFINITION du bloc (objets BLOCK*GRIP, code 1010,
;;;     coordonnées du bloc), transformée par l'INSERT. C'est la position
;;;     de la définition. Pour un paramètre linéaire, la poignée
;;;     d'extrémité est recalculée à partir de la valeur courante de la
;;;     propriété dynamique (GetDynamicBlockProperties) : base + direction
;;;     x valeur. Les autres paramètres (point, XY, rotation, polaire,
;;;     symétrie, visibilité, consultation) restent à la position de la
;;;     définition : exacte seulement si l'instance n'a pas été modifiée,
;;;     et fausse si une action a déplacé la poignée. Les valeurs courantes
;;;     d'une instance sont aussi rangées dans son dictionnaire d'extension
;;;     (AcDbBlockRepresentation/AppDataCache/ACAD_ENHANCEDBLOCKDATA) sous
;;;     un format non documenté : non lu.
;;;     Ce calcul est À QUALIFIER sur CAO ; l'alternative est une fonction
;;;     .NET de test (Entity.GetGripPoints), hors de ce sous-projet.

(defun tv--entree-dictionnaire (ename-dico cle / donnees)
  (if ename-dico
    (progn
      (setq donnees (tv--essayer 'dictsearch (list ename-dico cle)))
      (if donnees (cdr (assoc -1 donnees))))))

(defun tv--dictionnaire-extension (ename / donnees reste trouve paire)
  ;; Dictionnaire d'extension d'un objet (groupe 102 {ACAD_XDICTIONARY 360}).
  ;; À défaut de groupe 102 (BLOCK_RECORD sous clautolisp 2.5.10), le
  ;; premier 360 qui désigne un DICTIONARY.
  (setq donnees (entget ename))
  (setq reste (member '(102 . "{ACAD_XDICTIONARY") donnees))
  (if reste
    (setq trouve (cdr (assoc 360 reste)))
    (foreach paire donnees
      (if (and (null trouve)
               (= (car paire) 360)
               (= (cdr (assoc 0 (entget (cdr paire)))) "DICTIONARY"))
        (setq trouve (cdr paire)))))
  trouve)

(defun tv--enregistrement-bloc (nom / bloc)
  ;; BLOCK_RECORD du bloc NOM.
  (setq bloc (tblobjname "BLOCK" nom))
  (if bloc (cdr (assoc 330 (entget bloc)))))

(defun tv--definition-dynamique (donnees-insert / enregistrement xd rep repdata def)
  ;; BLOCK_RECORD de la définition dynamique d'un INSERT : par la
  ;; représentation de l'instance (AcDbRepData, 340), sinon le bloc même.
  (setq enregistrement (tv--enregistrement-bloc (cdr (assoc 2 donnees-insert))))
  (setq xd (tv--dictionnaire-extension (cdr (assoc -1 donnees-insert))))
  (setq rep (tv--entree-dictionnaire xd "AcDbBlockRepresentation"))
  (setq repdata (tv--entree-dictionnaire rep "AcDbRepData"))
  (if repdata (setq def (cdr (assoc 340 (entget repdata)))))
  (if def def enregistrement))

(defun tv--noeuds-graphe (enregistrement / xd graphe paire resultat)
  ;; Données (entget) des nœuds du graphe d'évaluation d'une définition.
  (setq xd (tv--dictionnaire-extension enregistrement))
  (setq graphe (tv--entree-dictionnaire xd "ACAD_ENHANCEDBLOCK"))
  (if graphe
    (foreach paire (entget graphe)
      (if (and (= (car paire) 360) (entget (cdr paire)))
        (setq resultat (cons (entget (cdr paire)) resultat)))))
  (reverse resultat))

(defun tv--valeurs-code (code donnees / paire resultat)
  (foreach paire donnees
    (if (= (car paire) code) (setq resultat (cons (cdr paire) resultat))))
  (reverse resultat))

(defun tv--bloc->scg (point donnees-insert base / ech rot x y z ins)
  ;; Point en coordonnées du bloc -> SCG, par la transformation de l'INSERT.
  (setq ech (list (cond ((cdr (assoc 41 donnees-insert))) (1.0))
                  (cond ((cdr (assoc 42 donnees-insert))) (1.0))
                  (cond ((cdr (assoc 43 donnees-insert))) (1.0))))
  (setq rot (cond ((cdr (assoc 50 donnees-insert))) (0.0)))
  (setq x (* (car ech) (- (car point) (car base)))
        y (* (cadr ech) (- (cadr point) (cadr base)))
        z (* (caddr ech) (- (caddr point) (caddr base))))
  (setq ins (cdr (assoc 10 donnees-insert)))
  (tv--ocs->scg
    (list (+ (car ins) (- (* x (cos rot)) (* y (sin rot))))
          (+ (cadr ins) (+ (* x (sin rot)) (* y (cos rot))))
          (+ (caddr ins) z))
    donnees-insert))

(defun tv--poignees-parametres (donnees-insert / def noeuds noeud par-id nom id poignee point base bloc valeurs resultat)
  ;; (("parametre" nom point) ...) des paramètres dynamiques (voir plus haut).
  (setq def (tv--definition-dynamique donnees-insert))
  (setq valeurs (tv--valeurs-dynamiques (cdr (assoc -1 donnees-insert))))
  (setq noeuds (if def (tv--noeuds-graphe def)))
  (foreach noeud noeuds
    (setq par-id (cons (list (cdr (assoc 90 noeud)) noeud) par-id)))
  (if noeuds
    (progn
      (setq bloc (tblobjname "BLOCK" (cdr (assoc 2 (entget def)))))
      (setq base (if bloc (cdr (assoc 10 (entget bloc))) (list 0.0 0.0 0.0)))))
  (foreach noeud noeuds
    (if (and (wcmatch (cdr (assoc 0 noeud)) "BLOCK*PARAMETER")
             (not (wcmatch (cdr (assoc 0 noeud)) "*ACTION*")))
      (progn
        (setq nom (cond ((cdr (assoc 305 noeud))) ((cdr (assoc 300 noeud))) ("?")))
        (foreach id (tv--valeurs-code 91 noeud)
          (setq poignee (cadr (assoc id par-id)))
          (if (and poignee
                   (/= id 0)
                   (wcmatch (cdr (assoc 0 poignee)) "BLOCK*GRIP")
                   (setq point (cdr (assoc 1010 poignee))))
            (progn
              (if (= (cdr (assoc 0 noeud)) "BLOCKLINEARPARAMETER")
                (setq point (tv--poignee-lineaire noeud point (cadr (assoc nom valeurs)))))
              (setq resultat
                     (cons (list "parametre" nom (tv--bloc->scg point donnees-insert base))
                           resultat))))))))
  (reverse resultat))

(defun tv--valeurs-dynamiques (ename / objet proprietes propriete resultat)
  ;; ((nom valeur) ...) des propriétés dynamiques courantes d'un INSERT.
  (setq objet (tv--essayer 'vlax-ename->vla-object (list ename)))
  (if objet
    (setq proprietes (tv--essayer 'vlax-invoke (list objet 'GetDynamicBlockProperties))))
  (foreach propriete proprietes
    (setq resultat
           (cons (list (tv--essayer 'vla-get-propertyname (list propriete))
                       (tv--essayer 'vlax-variant-value
                                    (list (tv--essayer 'vla-get-value (list propriete)))))
                 resultat)))
  resultat)

(defun tv--poignee-lineaire (noeud point valeur / base fin longueur)
  ;; Poignée d'extrémité d'un paramètre linéaire : base + direction x
  ;; valeur courante, si la valeur est connue et que la poignée est à
  ;; l'extrémité (1011) de la définition ; POINT inchangé sinon.
  (setq base (cdr (assoc 1010 noeud))
        fin (cdr (assoc 1011 noeud)))
  (if (and base fin (numberp valeur) (equal point fin 1.0e-6))
    (progn
      (setq longueur (distance base fin))
      (if (> longueur 1.0e-12)
        (mapcar '(lambda (tv--b tv--f) (+ tv--b (* (- tv--f tv--b) (/ valeur longueur))))
                base fin)
        point))
    point))

;|
  @Global
  Poignées d'un objet, avec leur rôle et leur position.
  @Param objet any: handle (document actif) ou description.
  @Returns list: ((role nom point-scg) ...), role parmi "bloc" (nom du
    bloc), "attribut" (étiquette), "parametre" (nom de la propriété
    dynamique, position à qualifier), "insertion" (type d'entité).
|;
(defun tv:poignees (objet / designe donnees type-entite attribut resultat)
  (setq designe (tv--designer objet))
  (setq donnees (entget (cadr designe)))
  (setq type-entite (cdr (assoc 0 donnees)))
  (cond
    ((= type-entite "INSERT")
     (setq resultat
            (list (list "bloc" (tv--nom-bloc-effectif (cadr designe) donnees)
                        (tv--point-scg 10 donnees))))
     (foreach attribut (tv--attributs (cadr designe))
       (setq resultat (cons (list "attribut" (car attribut) (caddr attribut)) resultat)))
     (setq resultat (append (reverse resultat)
                            (tv--essayer 'tv--poignees-parametres (list donnees)))))
    ((= type-entite "ATTRIB")
     (setq resultat (list (list "attribut" (cdr (assoc 2 donnees)) (tv--point-attribut donnees)))))
    (t
     (setq resultat (list (list "insertion" type-entite (tv--point-scg 10 donnees))))))
  resultat)

;|
  @Global
  Poignée d'un objet désignée par son rôle et son nom (casse ignorée).
  @Param objet any: handle (document actif) ou description.
  @Param role string: "bloc", "attribut", "parametre" ou "insertion".
  @Param nom string: nom du bloc, étiquette ou nom du paramètre.
  @Returns list: point en SCG, ou nil.
|;
(defun tv:poignee (objet role nom)
  (tv--chercher-poignee (tv:poignees objet) role nom))

(defun tv--chercher-poignee (poignees role nom / poignee trouve)
  ;; Rôle "insertion" sans nom : la poignée d'insertion d'un bloc ("bloc")
  ;; ou d'une autre entité ("insertion").
  (foreach poignee poignees
    (if (and (null trouve)
             (if (and (= (strcase role) "INSERTION") (null nom))
               (member (strcase (car poignee)) '("BLOC" "INSERTION"))
               (and (= (strcase (car poignee)) (strcase role))
                    nom
                    (= (strcase (cadr poignee)) (strcase nom)))))
      (setq trouve (caddr poignee))))
  trouve)

;;; ------------------------------------------------------------------
;;; Présélection
;;; ------------------------------------------------------------------

;|
  @Global
  Présélectionne des objets du document actif (sssetfirst) : leurs
  poignées s'affichent comme après un clic. Met PICKFIRST à 1 s'il vaut
  0 (sans présélection, sssetfirst n'affiche rien).
  @Param objets list: liste de désignations (handles ou descriptions),
    ou une seule désignation.
  @Returns int: nombre d'objets présélectionnés.
|;
(defun tv:preselectionner (objets / jeu objet designe)
  (if (or (= (type objets) 'STR)
          (tv--description-p objets)
          (tv--designation-scenario-p objets))
    (setq objets (list objets)))
  (if (= (getvar "PICKFIRST") 0) (setvar "PICKFIRST" 1))
  (setq jeu (ssadd))
  (foreach objet objets
    (setq designe (tv--designer objet))
    (if (not (tv--document-actif-p (car designe)))
      (tv--erreur "tv:preselectionner : objet hors du document actif"))
    (ssadd (cadr designe) jeu))
  (sssetfirst nil jeu)
  (sslength jeu))

;;; ------------------------------------------------------------------
;;; Vérifications autolisp-test
;;; ------------------------------------------------------------------

(defun tv--statut-test (statut)
  (cond
    ((member statut '(:ok ok)) "ok")
    ((member statut '(:fail fail)) "echec")
    ((member statut '(:skip skip)) "omis")
    (t "erreur")))

;|
  @Global
  Exécute une suite ou un test autolisp-test déjà chargé (le
  verifications.lsp du cas), sans rapport JUnit ni sortie console du
  framework.
  @Param designation string: "suite" ou "suite/test".
  @Returns list: (verdict total ok echecs erreurs omis details), verdict
    "reussi" ou "echec", details ((suite test statut message) ...),
    statut parmi "ok" "echec" "erreur" "omis".
|;
(defun tv:verifier (designation / pos suite nom cellule tests test res statut total ok echecs erreurs omis details)
  (if (or (not (boundp '*t:suites*)) (null (car (atoms-family 1 '("t:run-test")))))
    (tv--erreur "autolisp-test n'est pas chargé"))
  (setq pos (vl-string-search "/" designation))
  (if pos
    (setq suite (substr designation 1 pos)
          nom (substr designation (+ pos 2)))
    (setq suite designation))
  (setq cellule (assoc suite *t:suites*))
  (if (null cellule) (tv--erreur (strcat "suite inconnue : " suite)))
  (setq tests (reverse (cdr cellule)))
  (if nom
    (progn
      (setq tests (vl-remove-if-not '(lambda (tv--t) (= (car tv--t) nom)) tests))
      (if (null tests) (tv--erreur (strcat "test inconnu : " designation)))))
  (setq total 0 ok 0 echecs 0 erreurs 0 omis 0)
  (foreach test tests
    (setq res (t:run-test suite test))
    (setq statut (tv--statut-test (car res)))
    (setq total (1+ total))
    (cond
      ((= statut "ok") (setq ok (1+ ok)))
      ((= statut "echec") (setq echecs (1+ echecs)))
      ((= statut "omis") (setq omis (1+ omis)))
      (t (setq erreurs (1+ erreurs))))
    (setq details (cons (list suite (car test) statut
                              (if (cadddr res) (vl-princ-to-string (cadddr res))))
                        details)))
  (list (if (and (= echecs 0) (= erreurs 0)) "reussi" "echec")
        total ok echecs erreurs omis (reverse details)))

;;; ------------------------------------------------------------------
;;; Enregistrement DXF
;;; ------------------------------------------------------------------

(defun tv--type-dxf (version)
  ;; Constante AcSaveAsType du DXF de VERSION.
  (cond
    ((= version "2018") 65)
    ((= version "2013") 61)
    ((= version "2010") 49)
    ((= version "2007") 37)
    ((= version "2004") 25)
    ((= version "2000") 13)
    ((= version "R12") 1)
    (t (tv--erreur (strcat "version DXF inconnue : " version)))))

(defun tv--dxf-complet-p (chemin / f ligne derniere)
  ;; T si le DXF se termine par EOF.
  (if (and (findfile chemin) (vl-file-size chemin) (> (vl-file-size chemin) 0))
    (progn
      (setq f (open chemin "r"))
      (while (setq ligne (read-line f))
        (if (/= (vl-string-trim " \t\r" ligne) "")
          (setq derniere (vl-string-trim " \t\r" ligne))))
      (close f)
      (= derniere "EOF"))))

;|
  @Global
  Enregistre le document en DXF ASCII, version *tv:version-dxf*, sans
  boîte de dialogue (FILEDIA et EXPERT sauvegardés puis restaurés). Le
  document prend le nom du DXF (effet de SAVEAS) : c'est la dernière
  action d'un cas. Vérifie que le fichier est complet.
  @Param document any: document (nil pour l'actif, nom, chemin ou motif).
  @Param chemin string: chemin du DXF à écrire (remplacé s'il existe).
  @Returns string: le chemin écrit.
|;
(defun tv:enregistrer-dxf (document chemin / doc filedia expert r)
  (setq doc (tv--document document))
  (setq chemin (tv--chemin chemin))
  (if (findfile chemin) (vl-file-delete chemin))
  (setq filedia (getvar "FILEDIA")
        expert (getvar "EXPERT"))
  (setvar "FILEDIA" 0)
  (setvar "EXPERT" 5)
  (setq r (vl-catch-all-apply
            'vla-saveas
            (list doc (tv--remplacer chemin "/" (if (tv--windows-p) "\\" "/"))
                  (tv--type-dxf *tv:version-dxf*))))
  (setvar "FILEDIA" filedia)
  (setvar "EXPERT" expert)
  (if (vl-catch-all-error-p r)
    (tv--erreur (strcat "enregistrement DXF : " (tv--message-erreur r))))
  (if (not (tv--dxf-complet-p chemin))
    (tv--erreur (strcat "DXF incomplet ou absent : " chemin)))
  ;; Sous AutoCAD, vla-saveas appelé depuis Lisp ne déclenche pas
  ;; :vlr-saveComplete : le nouveau chemin est marqué vu ici, sans quoi
  ;; le prochain DOC-ACTIVE le signalerait comme DOC-OUVERT.
  (vl-catch-all-apply 'tv--marquer-vu (list (tv--cle-document doc)))
  chemin)

;;; ------------------------------------------------------------------
;;; Chargement dans un document
;;; ------------------------------------------------------------------
;;;
;;; Quand la sonde est chargée dans un document (vl-load-all, ou à
;;; l'ouverture d'un document) alors qu'elle est déjà installée (répertoire
;;; de travail au tableau noir), ce document installe ses propres réacteurs.

(if (tv:travail)
  (vl-catch-all-apply 'tv--installer-reacteurs nil))

(princ)
