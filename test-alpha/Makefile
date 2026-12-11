# Makefile de test-alpha : projet d'exemple d'autolisp-test.
#
# Tests rangés par répertoire : tests/unitaire/ (une suite par module) et
# tests/integration/ ; tests/_prelude.lsp charge les sources.
#
# Commandes (voir aussi « make help » et « make test-list ») :
#   make test                                   tous les groupes
#   make test-unitaire                          les quatre suites unitaires
#   make test-integration                       le test d'intégration D -> {P,C} -> O
#   make test-suite SUITE=unitaire/objet        une suite (un fichier)
#   make test-suite SUITE=unitaire/objet ONLY=objet/creation   un cas
#   make test ONLY=producteur                   une suite (defsuite), tous groupes
#
# Variables utiles : CAD=clautolisp|bricscad|autocad, VIA=alfe|direct,
# JUNIT_DIR=dir, SKIP=suite/test.

AUTOLISP_TEST_DIR    ?= ../autolisp-test
AUTOLISP_TEST_PROJECT = test-alpha
AUTOLISP_TEST_GROUPS  = unitaire integration
include $(AUTOLISP_TEST_DIR)/autolisp-test.mk

.PHONY:: clean
clean:
	rm -rf tests/.autolisp-workdir
