# Makefile de test-gamma : projet d'exemple d'autolisp-test.
#
# Tests à côté des sources : src/test-<module>.lsp et src/test-integration.lsp.
# tests/test-tous.lsp charge explicitement chaque fichier de tests ;
# tests/_prelude.lsp charge les sources une par une. Les groupes unitaire
# et integration nomment leurs suites (AUTOLISP_TEST_SUITES_<g>).
#
# Commandes (voir aussi « make help » et « make test-list ») :
#   make test                                   le fichier de chargement (groupe tous)
#   make test-unitaire                          les quatre suites unitaires
#   make test-integration                       le test d'intégration D -> {P,C} -> O
#   make test-suite SUITE=src/test-objet        une suite (un fichier)
#   make test-suite SUITE=src/test-objet ONLY=objet/creation   un cas
#   make test ONLY=producteur                   une suite (defsuite)
#
# Variables utiles : CAD=clautolisp|bricscad|autocad, VIA=alfe|direct,
# JUNIT_DIR=dir, SKIP=suite/test.

AUTOLISP_TEST_DIR             ?= ../autolisp-test
AUTOLISP_TEST_PROJECT          = test-gamma
AUTOLISP_TEST_GROUPS           = unitaire integration tous
AUTOLISP_TEST_DEFAULT_GROUPS   = tous
AUTOLISP_TEST_SUITES_unitaire  = src/test-objet src/test-producteur \
                                 src/test-consommateur src/test-pilote
AUTOLISP_TEST_SUITES_integration = src/test-integration
include $(AUTOLISP_TEST_DIR)/autolisp-test.mk

.PHONY:: clean
clean:
	rm -rf tests/.autolisp-workdir
