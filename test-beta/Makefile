# Makefile de test-beta : projet d'exemple d'autolisp-test.
#
# Tests en fichiers à plat : tests/test-unitaire-<module>.lsp et
# tests/test-integration-flux.lsp. tests/test-tous.lsp les charge par motif
# (tu:load-all) ; tests/_prelude.lsp charge les sources par motif.
#
# Commandes (voir aussi « make help » et « make test-list ») :
#   make test                                   le fichier de chargement (groupe tous)
#   make test-unitaire                          les quatre suites unitaires
#   make test-integration                       le test d'intégration D -> {P,C} -> O
#   make test-suite SUITE=test-unitaire-objet   une suite (un fichier)
#   make test-suite SUITE=test-unitaire-objet ONLY=objet/creation   un cas
#   make test ONLY=producteur                   une suite (defsuite)
#
# Variables utiles : CAD=clautolisp|bricscad|autocad, VIA=alfe|direct,
# JUNIT_DIR=dir, SKIP=suite/test.

AUTOLISP_TEST_DIR            ?= ../autolisp-test
AUTOLISP_TEST_PROJECT         = test-beta
AUTOLISP_TEST_GROUPS          = unitaire integration tous
AUTOLISP_TEST_DEFAULT_GROUPS  = tous
include $(AUTOLISP_TEST_DIR)/autolisp-test.mk

.PHONY:: clean
clean:
	rm -rf tests/.autolisp-workdir
