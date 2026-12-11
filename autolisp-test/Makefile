# Makefile d'autolisp-test : tests du framework, du harnais et des points
# d'entrée (autolisp-test.mk, scripts/autolisp-test-run.sh).
#
# Les tests sont écrits en Python et pilotent clautolisp (et alfe, make,
# gmake quand ils sont présents ; sinon les cas concernés sont sautés).

PYTHON ?= python3

TESTS = \
	tests/test_fixtures.py \
	tests/test_native_junit.py \
	tests/test_skip.py \
	tests/test_entry_points.py

.PHONY: test test-ci test-clautolisp test-entry-points

test test-ci test-clautolisp:
	@set -e ; for t in $(TESTS) ; do echo "== $$t" ; $(PYTHON) $$t ; done

test-entry-points:
	$(PYTHON) tests/test_entry_points.py
