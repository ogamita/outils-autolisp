# autolisp-test.mk --- Cibles de test des projets AutoLISP (autolisp-test).
#
# Le Makefile du projet déclare ses groupes PUIS inclut ce fichier :
#
#   AUTOLISP_TEST_DIR    ?= ../outils-autolisp/autolisp-test
#   AUTOLISP_TEST_GROUPS  = foo unitaire
#   include $(AUTOLISP_TEST_DIR)/autolisp-test.mk
#
# Cibles :
#   make test                       groupes de AUTOLISP_TEST_DEFAULT_GROUPS
#   make test-<groupe>              un groupe (tests/<groupe>/, manifeste
#                                   tests/test-<groupe>.lsp ou
#                                   tests/test-<groupe>-*.lsp)
#   make test-suite SUITE=foo/a     une ou plusieurs suites (fichiers)
#   make test-list [SUITE=...]      affiche la sélection, n'exécute rien
#   make test-groups                groupes déclarés et leur moteur
#   make test-place GROUP=g NEW=nom où écrire une nouvelle suite du groupe g
#                                   et ce qu'il faut modifier pour la charger
#   make test-sources [SUITE=...]   fichiers chargés par les préludes de la
#                                   sélection (clautolisp, aucune suite)
#   make help                       aide (section ajoutée par help::)
#
# Variables de la ligne de commande :
#   CAD=clautolisp|bricscad|autocad   moteur
#   VIA=alfe|direct|scr|<lanceur>     mode de lancement
#   SUITE=...  ONLY=suite[/test]  SKIP=suite/test  JUNIT_DIR=dir  TEST_TIMEOUT=s
#   GROUP=g NEW=nom (test-place)
#
# Contraintes pour le Makefile qui inclut ce fichier : n'écrire que
# « .PHONY:: » et « help:: » (deux-points doubles). GNU Make refuse qu'une
# même cible ait des règles « : » et « :: ».
#
# Les variables par groupe (AUTOLISP_TEST_CAD_<g>, _VIA_<g>[_<cao>],
# _OPTIONS_<g>_<cao>, _DEPS_<g>, _SUITES_<g>) doivent être posées AVANT
# l'include. AUTOLISP_TEST_SUITES_<g> donne explicitement les suites du
# groupe (sélecteurs relatifs au dépôt, motifs admis), par exemple des
# fichiers de tests rangés à côté des sources : src/test-*.lsp. Pour
# un groupe à tiret, la forme soulignée est acceptée (cad_activex pour
# cad-activex), car les variables de CI GitLab n'admettent pas le tiret.
#
# Voir autolisp-test/docs/autolisp-test--manual.org.

AUTOLISP_TEST_MK_DIR := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))
AUTOLISP_TEST_DRIVER := $(AUTOLISP_TEST_MK_DIR)/scripts/autolisp-test-run.sh

# Plate-forme : windows, macos ou linux (lecture seule).
ifeq ($(OS),Windows_NT)
AUTOLISP_TEST_PLATFORM := windows
else ifeq ($(shell uname -s),Darwin)
AUTOLISP_TEST_PLATFORM := macos
else
AUTOLISP_TEST_PLATFORM := linux
endif

AUTOLISP_TEST_BASH          ?= bash
AUTOLISP_TEST_REPO          ?= $(CURDIR)
AUTOLISP_TEST_TESTS_DIR     ?= tests
AUTOLISP_TEST_PROJECT       ?= $(notdir $(CURDIR))
AUTOLISP_TEST_GROUPS        ?=
AUTOLISP_TEST_DEFAULT_GROUPS ?= $(AUTOLISP_TEST_GROUPS)
AUTOLISP_TEST_ENCODING      ?=
AUTOLISP_TEST_DWT           ?=
AUTOLISP_TEST_HOOKS         ?=
AUTOLISP_TEST_WORKDIR_ROOT  ?=
AUTOLISP_TEST_CASE_INSENSITIVE ?=
AUTOLISP_TEST_SCR_COMMAND   ?=
AUTOLISP_TEST_CAD           ?= clautolisp
AUTOLISP_TEST_VIA           ?= alfe
AUTOLISP_TEST_CLAUTOLISP_DIALECT ?= $(or $(CLAUTOLISP_DIALECT),strict)
AUTOLISP_TEST_OPTIONS_clautolisp ?= --host nihil --dialect $(AUTOLISP_TEST_CLAUTOLISP_DIALECT)
AUTOLISP_TEST_OPTIONS_bricscad   ?= --mode batch
AUTOLISP_TEST_OPTIONS_autocad    ?= --mode batch
CLAUTOLISP   ?= clautolisp
ALFE         ?= alfe
JUNIT_DIR    ?=
TEST_TIMEOUT ?= 600
SUITE        ?=
ONLY         ?=
SKIP         ?=
GROUP        ?=
NEW          ?=
# Options de clautolisp de make test-sources pour un groupe dont le moteur
# n'est pas clautolisp (ses préludes sont alors lus sous clautolisp).
AUTOLISP_TEST_SOURCES_OPTIONS ?= $(AUTOLISP_TEST_OPTIONS_clautolisp)

# $(call tu-var,PRÉFIXE,SUFFIXE) : $(PRÉFIXE_SUFFIXE), sinon la forme dont
# les tirets du suffixe sont remplacés par des soulignés.
tu-var = $(or $($(1)_$(2)),$($(1)_$(subst -,_,$(2))))

# Moteur effectif d'un groupe : CAD de la ligne de commande ou de
# l'environnement, sinon AUTOLISP_TEST_CAD_<g>, sinon AUTOLISP_TEST_CAD.
tu-cad = $(if $(filter command line environment,$(origin CAD)),$(CAD),$(or $(call tu-var,AUTOLISP_TEST_CAD,$(1)),$(AUTOLISP_TEST_CAD)))

# Mode effectif : VIA explicite, sinon _VIA_<g>_<cao>, _VIA_<g>, _VIA_<cao>,
# puis AUTOLISP_TEST_VIA.
tu-via = $(if $(filter command line environment,$(origin VIA)),$(VIA),$(or $(call tu-var,AUTOLISP_TEST_VIA,$(1)_$(2)),$(call tu-var,AUTOLISP_TEST_VIA,$(1)),$(AUTOLISP_TEST_VIA_$(2)),$(AUTOLISP_TEST_VIA)))

# Options effectives : _OPTIONS_<g>_<cao>, sinon _OPTIONS_<cao>.
tu-opts = $(or $(call tu-var,AUTOLISP_TEST_OPTIONS,$(1)_$(2)),$(AUTOLISP_TEST_OPTIONS_$(2)))

# Description d'un groupe pour le pilote : nom, moteur, mode, options.
tu-group-spec = '$(1)' '$(call tu-cad,$(1))' '$(call tu-via,$(1),$(call tu-cad,$(1)))' '$(call tu-opts,$(1),$(call tu-cad,$(1)))'

tu-default-spec = '$(call tu-cad,)' '$(call tu-via,,$(call tu-cad,))' '$(call tu-opts,,$(call tu-cad,))'

tu-quote = '$(subst ','"'"',$(1))'

AUTOLISP_TEST_RUN = $(AUTOLISP_TEST_BASH) '$(AUTOLISP_TEST_DRIVER)' \
	--repo '$(AUTOLISP_TEST_REPO)' \
	--tests-dir '$(AUTOLISP_TEST_TESTS_DIR)' \
	--project '$(AUTOLISP_TEST_PROJECT)' \
	$(foreach g,$(AUTOLISP_TEST_GROUPS),--group $(call tu-group-spec,$(g))) \
	$(foreach g,$(AUTOLISP_TEST_GROUPS),$(if $(call tu-var,AUTOLISP_TEST_SUITES,$(g)),--group-suites '$(g)' '$(strip $(call tu-var,AUTOLISP_TEST_SUITES,$(g)))')) \
	--default $(tu-default-spec) \
	$(if $(AUTOLISP_TEST_ENCODING),--encoding '$(AUTOLISP_TEST_ENCODING)') \
	$(if $(AUTOLISP_TEST_DWT),--dwt '$(AUTOLISP_TEST_DWT)') \
	$(foreach h,$(AUTOLISP_TEST_HOOKS),--hook '$(h)') \
	$(if $(JUNIT_DIR),--junit-dir '$(abspath $(JUNIT_DIR))') \
	$(if $(AUTOLISP_TEST_WORKDIR_ROOT),--workdir-root '$(abspath $(AUTOLISP_TEST_WORKDIR_ROOT))') \
	--timeout '$(TEST_TIMEOUT)' \
	$(if $(AUTOLISP_TEST_SCR_COMMAND),--scr-command $(call tu-quote,$(AUTOLISP_TEST_SCR_COMMAND))) \
	$(if $(ONLY),--only '$(ONLY)') \
	$(if $(SKIP),--skip '$(SKIP)') \
	$(if $(AUTOLISP_TEST_CASE_INSENSITIVE),--case-insensitive) \
	--sources-options '$(AUTOLISP_TEST_SOURCES_OPTIONS)' \
	--clautolisp '$(CLAUTOLISP)' --alfe '$(ALFE)'

define tu-group-rule
.PHONY:: test-$(1)
test-$(1): $(call tu-var,AUTOLISP_TEST_DEPS,$(1))
	@$$(AUTOLISP_TEST_RUN) run '$(1)'
endef
$(foreach g,$(AUTOLISP_TEST_GROUPS),$(eval $(call tu-group-rule,$(g))))

.PHONY:: test test-suite test-list test-groups test-place test-sources help

# Un seul appel du pilote pour tous les groupes : chaque groupe s'exécute
# même si un précédent échoue, et ONLY s'applique à l'ensemble des groupes.
test: $(foreach g,$(AUTOLISP_TEST_DEFAULT_GROUPS),$(call tu-var,AUTOLISP_TEST_DEPS,$(g)))
	@$(AUTOLISP_TEST_RUN) run $(foreach g,$(AUTOLISP_TEST_DEFAULT_GROUPS),'$(g)')

test-suite:
	@test -n '$(strip $(SUITE))' || { echo 'make test-suite : SUITE=... requis (ex. SUITE=foo/suite1)' >&2; exit 2; }
	@$(AUTOLISP_TEST_RUN) run $(foreach s,$(SUITE),'$(s)')

test-list:
	@$(AUTOLISP_TEST_RUN) list $(foreach s,$(or $(SUITE),$(AUTOLISP_TEST_DEFAULT_GROUPS)),'$(s)')

test-place:
	@test -n '$(strip $(GROUP))' && test -n '$(strip $(NEW))' || { echo 'make test-place : GROUP=... NEW=... requis (ex. GROUP=unitaire NEW=objet)' >&2; exit 2; }
	@$(AUTOLISP_TEST_RUN) place '$(GROUP)' '$(NEW)'

test-sources:
	@$(AUTOLISP_TEST_RUN) sources $(foreach s,$(or $(SUITE),$(AUTOLISP_TEST_DEFAULT_GROUPS)),'$(s)')

test-groups:
	@$(foreach g,$(AUTOLISP_TEST_GROUPS),printf '%-20s %s %s %s\n' $(call tu-group-spec,$(g));)

help::
	@echo "Tests (autolisp-test) :"
	@echo "  make test                      groupes : $(AUTOLISP_TEST_DEFAULT_GROUPS)"
	@echo "  make test-<groupe>             groupes déclarés : $(AUTOLISP_TEST_GROUPS)"
	@echo "  make test-suite SUITE=g/s      une ou plusieurs suites (fichiers)"
	@echo "  make test-list [SUITE=...]     sélection résolue, sans exécution"
	@echo "  make test-groups               moteur et mode de chaque groupe"
	@echo "  make test-place GROUP=g NEW=n  emplacement d'une nouvelle suite"
	@echo "  make test-sources [SUITE=...]  sources chargées par les préludes"
	@echo "  Variables : CAD=clautolisp|bricscad|autocad VIA=alfe|direct|scr"
	@echo "              ONLY=suite[/test] SKIP=suite/test JUNIT_DIR=dir"
