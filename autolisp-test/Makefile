# Makefile d'autolisp-test : tests du framework, du harnais et des points
# d'entrée (autolisp-test.mk, scripts/autolisp-test-run.sh).
#
# Les tests sont écrits en Python et pilotent clautolisp (et alfe, make,
# gmake quand ils sont présents ; sinon les cas concernés sont sautés).
#
# test-projets-exemples fait exécuter leurs tests aux projets d'exemple
# ../test-alpha, ../test-beta et ../test-gamma (tests par répertoire, à plat
# avec chargement par motif, à côté des sources avec chargement explicite)
# et vérifie les cas exécutés. PROJETS= en restreint la liste.

PYTHON ?= python3
PROJETS ?=

TESTS = \
	tests/test_fixtures.py \
	tests/test_native_junit.py \
	tests/test_skip.py \
	tests/test_entry_points.py \
	tests/test_ordre_chargement.py \
	tests/test_projets_exemples.py

.PHONY: test test-ci test-clautolisp test-entry-points test-projets-exemples

test test-ci test-clautolisp:
	@set -e ; for t in $(TESTS) ; do echo "== $$t" ; $(PYTHON) $$t ; done

test-entry-points:
	$(PYTHON) tests/test_entry_points.py

test-projets-exemples:
	$(PYTHON) tests/test_projets_exemples.py $(PROJETS)
