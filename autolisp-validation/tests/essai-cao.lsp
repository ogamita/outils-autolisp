;;; essai-cao.lsp --- Essai de la sonde sur une CAO (AutoCAD, BricsCAD)
;;;
;;; À charger dans une CAO lancée avec son interface graphique (alfe, mode
;;; interactif), dans un dessin neuf, après :
;;;
;;;   ../autolisp-test/test-framework.lsp
;;;   src/autolisp-validation.lsp
;;;   tests/donnees/fabriquer-dessin.lsp
;;;
;;; puis lancer la commande TVESSAI. Le répertoire de travail vient de la
;;; variable d'environnement TVT_TRAVAIL, sinon de TEMPPREFIX + tv-essai ;
;;; le chemin de la sonde (pour vl-load-all) de TVT_SOURCE, sinon de
;;; findfile.
;;;
;;; TVESSAI exécute les vérifications qui n'ont pas besoin d'un geste de
;;; l'utilisateur et écrit TRAVAIL/essai-cao.txt (une ligne par étape :
;;; nom, OK ou ECHEC, valeur imprimée par tv:imprimer). Il affiche ensuite
;;; les étapes manuelles (annulation par Échap, ._NEW, fermeture, capture
;;; d'écran). Le journal TRAVAIL/sonde/journal.txt et le DXF écrit sont
;;; enfin relus octet par octet hors de la CAO (encodage, fins de ligne).

(setq *tvt-essai* nil)

(defun tvt-essai-noter (tvt-en-nom tvt-en-fn tvt-en-args / tvt-en-r)
  ;; Exécute (TVT-EN-FN . TVT-EN-ARGS) et note le résultat dans *tvt-essai*.
  ;; Locaux préfixés : les fonctions passées voient ces liaisons dynamiques.
  (setq tvt-en-r (vl-catch-all-apply tvt-en-fn tvt-en-args))
  (setq *tvt-essai*
        (cons (if (vl-catch-all-error-p tvt-en-r)
                (list tvt-en-nom "ECHEC" (vl-catch-all-error-message tvt-en-r))
                (list tvt-en-nom "OK" tvt-en-r))
              *tvt-essai*))
  (if (vl-catch-all-error-p tvt-en-r) nil tvt-en-r))

(defun tvt-essai-variables (/ tvt-ev-nom tvt-ev-resultat)
  (foreach tvt-ev-nom '("LISPSYS" "PRODUCT" "ACADVER" "PLATFORM" "DWGCODEPAGE"
                        "VIEWCTR" "VIEWSIZE" "SCREENSIZE" "VIEWDIR" "PICKFIRST"
                        "FILEDIA" "EXPERT")
    (setq tvt-ev-resultat (cons (list tvt-ev-nom (getvar tvt-ev-nom)) tvt-ev-resultat)))
  (reverse tvt-ev-resultat))

(defun tvt-essai-premieres-lignes (tvt-pl-chemin tvt-pl-n / tvt-pl-f tvt-pl-ligne tvt-pl-resultat)
  ;; Les TVT-PL-N premières lignes d'un fichier (lecture texte).
  (setq tvt-pl-f (open tvt-pl-chemin "r"))
  (if tvt-pl-f
    (progn
      (while (and (> tvt-pl-n 0) (setq tvt-pl-ligne (read-line tvt-pl-f)))
        (setq tvt-pl-resultat (cons tvt-pl-ligne tvt-pl-resultat))
        (setq tvt-pl-n (1- tvt-pl-n)))
      (close tvt-pl-f)))
  (reverse tvt-pl-resultat))

(defun tvt-essai-cao (tvt-ec-travail / tvt-ec-source tvt-ec-objet tvt-ec-poignees
                                       tvt-ec-point tvt-ec-dxf tvt-ec-rapport tvt-ec-etape)
  (setq *tvt-essai* nil)
  (tvt-essai-noter "cao" 'tv--cao nil)
  (tvt-essai-noter "variables" 'tvt-essai-variables nil)
  (tvt-essai-noter "etat" 'tv:etat nil)
  (tvt-essai-noter "documents" 'tv:documents nil)
  (tvt-essai-noter "installer" 'tv:installer (list tvt-ec-travail))
  ;; Sonde dans les documents créés ensuite.
  (setq tvt-ec-source (getenv "TVT_SOURCE"))
  (if (or (null tvt-ec-source) (= tvt-ec-source ""))
    (setq tvt-ec-source (findfile "autolisp-validation.lsp")))
  (if tvt-ec-source
    (tvt-essai-noter "charger-partout" 'tv:charger-partout (list tvt-ec-source))
    (tvt-essai-noter "charger-partout" 'tv--erreur
                     (list "autolisp-validation.lsp introuvable (TVT_SOURCE)")))
  ;; Commande terminée : CMD-DEBUT et CMD-FIN dans le journal.
  (tvt-essai-noter "fabriquer-dessin" 'tvt-fabriquer-dessin nil)
  ;; Par SendCommand : appelé par alfe (automation), l'essai n'est pas dans
  ;; un contexte de commande et AutoCAD y refuse command (« fonction
  ;; d'ordre incorrecte », non rattrapable). La ligne est tracée après le
  ;; retour de TVESSAI ; le journal la montre.
  (tvt-essai-noter "commande LINE (SendCommand)"
                   'vla-sendcommand
                   (list (vla-get-activedocument (vlax-get-acad-object))
                         "._LINE 0,-50 10,-50  "))
  ;; Résolution d'objets.
  (setq tvt-ec-objet
        (tvt-essai-noter "objet-par-uuid attribut" 'tv:objet-par-uuid
                         (list nil "uuid-attribut-2")))
  (tvt-essai-noter "objet-par-uuid xdata" 'tv:objet-par-uuid (list nil "uuid-xdata-ligne"))
  (tvt-essai-noter "objets-par-bloc" 'tv:objets-par-bloc (list nil "TVB" "NOM" "A1"))
  (tvt-essai-noter "objet-le-plus-proche" 'tv:objet-le-plus-proche
                   (list nil "L2" '(5.0 -29.0 0.0)))
  ;; Poignées, zoom et coordonnées écran de l'INSERT 2 (100,50).
  (if tvt-ec-objet
    (progn
      (setq tvt-ec-poignees (tvt-essai-noter "poignees" 'tv:poignees (list tvt-ec-objet)))
      (tvt-essai-noter "zoom-objet" 'tv:zoom-objet (list tvt-ec-objet 0.25))
      (tvt-essai-noter "variables apres zoom" 'tvt-essai-variables nil)
      (foreach tvt-ec-point (list '(100.0 50.0 0.0) '(10.0 20.0 0.0))
        (tvt-essai-noter (strcat "ecran " (vl-prin1-to-string tvt-ec-point))
                         'tv:ecran (list tvt-ec-point)))
      (tvt-essai-noter "preselectionner" 'tv:preselectionner (list (list tvt-ec-objet)))))
  ;; Fonctions écran du pilote (désignations du scénario).
  (tvt-essai-noter "ecran-objet" 'tv:ecran-objet (list '(bloc "TVB" "NOM" "A1")))
  (tvt-essai-noter "ecran-poignee" 'tv:ecran-poignee
                   (list '(poignee (bloc "TVB" "NOM" "A1") "attribut" "NOM")))
  (tvt-essai-noter "ecran-point" 'tv:ecran-point (list '(11.0 21.0)))
  ;; Enregistrement DXF : DOC-SAUVE dans le journal, en-tête du fichier.
  (setq tvt-ec-dxf (strcat (tv--chemin tvt-ec-travail) "/essai-cao.dxf"))
  (if (tvt-essai-noter "enregistrer-dxf" 'tv:enregistrer-dxf (list nil tvt-ec-dxf))
    (tvt-essai-noter "en-tete dxf" 'tvt-essai-premieres-lignes (list tvt-ec-dxf 12)))
  (tvt-essai-noter "etat apres dxf" 'tv:etat nil)
  (tvt-essai-noter "requete" 'tv:repondre (list 1 '(tv:etat)))
  ;; Rapport.
  (setq tvt-ec-rapport nil)
  (foreach tvt-ec-etape (reverse *tvt-essai*)
    (setq tvt-ec-rapport
          (cons (strcat (car tvt-ec-etape) "\t" (cadr tvt-ec-etape) "\t"
                        (tv:imprimer (caddr tvt-ec-etape)))
                tvt-ec-rapport)))
  (tv--ecrire-fichier (strcat (tv--chemin tvt-ec-travail) "/essai-cao.txt")
                      (reverse tvt-ec-rapport))
  (reverse *tvt-essai*))

(defun C:TVESSAI (/ tvt-c-travail tvt-c-etape tvt-c-echecs)
  (setq tvt-c-travail (getenv "TVT_TRAVAIL"))
  (if (or (null tvt-c-travail) (= tvt-c-travail ""))
    (setq tvt-c-travail (strcat (getvar "TEMPPREFIX") "tv-essai")))
  (setq tvt-c-echecs 0)
  (foreach tvt-c-etape (tvt-essai-cao tvt-c-travail)
    (if (= (cadr tvt-c-etape) "ECHEC")
      (progn
        (setq tvt-c-echecs (1+ tvt-c-echecs))
        (princ (strcat "\nECHEC " (car tvt-c-etape) " : " (vl-princ-to-string (caddr tvt-c-etape)))))))
  (princ (strcat "\nTVESSAI : " (itoa tvt-c-echecs) " échec(s) ; rapport : "
                 (tv--chemin tvt-c-travail) "/essai-cao.txt"))
  (princ "\nÉtapes manuelles, puis relire sonde/journal.txt :")
  (princ "\n  1. LINE puis Échap                 -> CMD-DEBUT, CMD-ANNULEE")
  (princ "\n  2. ._NEW                           -> DOC-CREE, DOC-ACTIVE")
  (princ "\n  3. dans le nouveau document : (tv:etat) répond (sonde présente) ; LINE, Entrée")
  (princ "\n  4. revenir au premier document     -> DOC-ACTIVE (une seule ligne)")
  (princ "\n  5. fermer le nouveau document      -> DOC-FERME")
  (princ "\n  6. (tv:ecran '(100.0 50.0 0.0)) comparé à une capture de la zone de dessin")
  (princ "\n  7. (/ 1 0) à la ligne de commande  -> LISP-ERREUR")
  (princ))
