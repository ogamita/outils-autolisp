# autolisp-validation --- sonde des tests de validation EPURE+GUI
#
# Tests sans CAO (clautolisp), dans cet ordre :
#   1. la suite principale (tests/validation-tests.lsp), qui enregistre
#      aussi le dessin de test en DXF (tests/.travail/dxf/) ;
#   2. les tests sur ce DXF rouvert par clautolisp --dwg (tests/dxf-tests.lsp) ;
#   3. les octets du journal et des résultats (tests/test_fichiers.py).
#
# Les tests avec CAO (réacteurs, documents, coordonnées écran, DXF des
# deux CAO) demandent l'interface graphique de la CAO : voir le manuel,
# chapitre « Tests avec CAO ». Ce sous-projet n'est donc pas dans
# CAD_SUBPROJECTS du Makefile racine, et ce Makefile n'inclut pas
# makefiles/common.mk (dont la cible test-clautolisp ne lance qu'une suite).
#
# Rapport JUnit facultatif : make test-clautolisp JUNIT_DIR=<répertoire absolu>.

TEST_SUITE = autolisp-validation

CLAUTOLISP ?= clautolisp
PYTHON     ?= python3

# Les littéraux accentués des tests doivent être lus comme sur une CAO
# Unicode : dialecte bricscad (strict les lit en multi-octets).
CLAUTOLISP_DIALECT ?= bricscad

JUNIT_DIR ?=

# Même convention que makefiles/common.mk.
junit-env = $(if $(JUNIT_DIR),mkdir -p "$(JUNIT_DIR)" && )AUTOLISP_TEST_PROJECT_DIR="$(CURDIR)" $(if $(JUNIT_DIR),AUTOLISP_TEST_JUNIT="$(JUNIT_DIR)/$(TEST_SUITE)-$(1).xml")

TEST_SOURCES = \
	-l ../autolisp-test/test-framework.lsp \
	-l src/autolisp-validation.lsp \
	-l tests/donnees/fabriquer-dessin.lsp \
	-l tests/validation-tests.lsp \
	-l tests/run-tests.lsp

DXF_TEST_SOURCES = \
	-l ../autolisp-test/test-framework.lsp \
	-l src/autolisp-validation.lsp \
	-l tests/dxf-tests.lsp \
	-l tests/run-tests.lsp

DXF_TEST = tests/.travail/dxf/blocs-attributs.dxf

.PHONY: test test-ci test-clautolisp test-principal-clautolisp \
	test-dxf-clautolisp test-fichiers clean clean-travail

test test-ci: test-clautolisp

test-clautolisp:
	$(MAKE) clean-travail
	$(MAKE) test-principal-clautolisp
	$(MAKE) test-dxf-clautolisp
	$(MAKE) test-fichiers

test-principal-clautolisp:
	$(call junit-env,clautolisp) $(CLAUTOLISP) -norc --dialect $(CLAUTOLISP_DIALECT) -q \
	  $(TEST_SOURCES) -x '(C:MAIN)' -x '(quit)'

test-dxf-clautolisp:
	@test -f $(DXF_TEST) || \
	  { echo "test-dxf-clautolisp : $(DXF_TEST) absent, lancer d'abord test-principal-clautolisp" >&2 ; exit 1 ; }
	$(call junit-env,clautolisp-dxf) TVT_SUITE=autolisp-validation-dxf \
	  $(CLAUTOLISP) -norc --dialect $(CLAUTOLISP_DIALECT) -q --dwg $(DXF_TEST) \
	  $(DXF_TEST_SOURCES) -x '(C:MAIN)' -x '(quit)'

test-fichiers:
	CLAUTOLISP="$(CLAUTOLISP)" CLAUTOLISP_DIALECT="$(CLAUTOLISP_DIALECT)" $(PYTHON) tests/test_fichiers.py

clean-travail:
	rm -rf tests/.travail

clean: clean-travail
