# csharp-hash-table --- table de hachage AutoLISP adossée à une DLL .NET
#
# Compilation (dotnet SDK) :
#   make build                 cœur + DLL AutoCAD + DLL BricsCAD
#   make build-acad            build/acad/csharp-hash-table-acad.dll
#   make build-bricscad        build/bricscad/csharp-hash-table-bricscad.dll
#   ACAD_DIR=... BRICSCAD_DIR=...   répertoires d'installation des CAO
# Tests :
#   make test-core             tests C# (sans CAO) : sémantique + complexité O(1)
#   make test-clautolisp       couche Lisp sur le backend de référence (pur Lisp)
#   make test-autocad          charge la DLL AutoCAD (alfe/accoreconsole) + tests Lisp
#   make test-bricscad         idem avec la DLL BricsCAD
#   make test                  tout ce qui précède (moteurs disponibles)
#   make test-load-autocad / test-load-bricscad   chargement seul de la DLL
# Voir docs/csharp-hash-table--manual.org.

TEST_SUITE = csharp-hash-table

CH_VERSION  := $(shell cat ../VERSION)
DOTNET      ?= dotnet
CONFIG      ?= Release
ACAD_DIR    ?= C:\Program Files\Autodesk\AutoCAD 2022
BRICSCAD_DIR ?= C:\Program Files\Bricsys\BricsCAD V25 fr_FR

# Sous un shell MSYS2 minimal, dotnet/NuGet n'a ni USERPROFILE, APPDATA, ProgramData ni ProgramFiles.
ifeq ($(USERPROFILE),)
export USERPROFILE := C:\Users\$(notdir $(HOME))
export APPDATA := $(USERPROFILE)\AppData\Roaming
export LOCALAPPDATA := $(USERPROFILE)\AppData\Local
export ProgramData ?= C:\ProgramData
export ProgramFiles ?= C:\Program Files
endif

# Chemin « fenêtré » du projet (alfe et les CAO sont des programmes Windows).
WINDIR := $(shell pwd -W 2>/dev/null || pwd)

DLL_ACAD    = $(WINDIR)/build/acad/csharp-hash-table-acad.dll
DLL_BRICSCAD = $(WINDIR)/build/bricscad/csharp-hash-table-bricscad.dll

# alfe n'auto-détecte pas toujours accoreconsole : on le désigne s'il existe.
ifneq ($(wildcard C:/Program\ Files/Autodesk/AutoCAD\ 2022/accoreconsole.exe),)
export AUTOCAD_ACCORECONSOLE ?= C:/Program Files/Autodesk/AutoCAD 2022/accoreconsole.exe
endif

FRAMEWORK = -l ../autolisp-test/test-framework.lsp
LISP_TESTS = -l tests/lisp/ch-tests.lsp -l tests/lisp/run-tests.lsp

TEST_SOURCES = $(FRAMEWORK) \
	-l ../autolisp-vector/src/autolisp-vector.lsp \
	-l ../autolisp-hash-table/src/autolisp-hash-table.lsp \
	-l src/lisp/csharp-hash-table.lsp \
	-l src/lisp/ch-reference-backend.lsp \
	$(LISP_TESTS)

CAD_SOURCES = $(FRAMEWORK) -l tests/lisp/load-dll.lsp \
	-l src/lisp/csharp-hash-table.lsp $(LISP_TESTS)

TEST_TARGETS = test-core test-clautolisp test-autocad test-bricscad

include ../makefiles/common.mk

# Sur les CAO, les sources diffèrent : DLL chargée par load-dll.lsp.
test-autocad:  TEST_SOURCES = $(CAD_SOURCES)
test-autocad:  export CH_DLL = $(DLL_ACAD)
test-autocad:  build-acad
test-bricscad: TEST_SOURCES = $(CAD_SOURCES)
test-bricscad: export CH_DLL = $(DLL_BRICSCAD)
test-bricscad: build-bricscad

.PHONY: all build build-core build-acad build-bricscad test-core \
	test-load-autocad test-load-bricscad clean help

all: build

build: build-core build-acad build-bricscad

build-core:
	$(DOTNET) build tests/core/CoreTests.csproj -c $(CONFIG) -v q

build-acad:
	$(DOTNET) build src/cad/ChAcad.csproj -c $(CONFIG) -v q -p:ChVersion=$(CH_VERSION) \
	  -p:ACAD_DIR="$(ACAD_DIR)" -o build/acad

build-bricscad:
	$(DOTNET) build src/cad/ChBricscad.csproj -c $(CONFIG) -v q -p:ChVersion=$(CH_VERSION) \
	  -p:BRICSCAD_DIR="$(BRICSCAD_DIR)" -o build/bricscad

test-core:
	$(DOTNET) run --project tests/core/CoreTests.csproj -c $(CONFIG) -v q

# Chargement seul : la DLL se charge-t-elle, la primitive répond-elle ?
test-load-autocad: build-acad
	CH_DLL="$(DLL_ACAD)" $(ALFE) -norc --autocad --mode batch -Esource UTF-8 \
	  -l $(CURDIR)/tests/lisp/load-dll.lsp -l $(CURDIR)/../autolisp-test/test-framework.lsp -l $(CURDIR)/src/lisp/csharp-hash-table.lsp \
	  -l $(CURDIR)/tests/lisp/check-load.lsp -x '(C:CHECK-LOAD)' -q

test-load-bricscad: build-bricscad
	CH_DLL="$(DLL_BRICSCAD)" $(ALFE) -norc --bricscad --mode batch -Esource UTF-8 \
	  -l $(CURDIR)/tests/lisp/load-dll.lsp -l $(CURDIR)/../autolisp-test/test-framework.lsp -l $(CURDIR)/src/lisp/csharp-hash-table.lsp \
	  -l $(CURDIR)/tests/lisp/check-load.lsp -x '(C:CHECK-LOAD)' -q

clean:
	rm -rf build tests/core/bin tests/core/obj src/cad/bin src/cad/obj

# ---------------------------------------------------------------------
# Benchmark : a-list / ch-hash-table / ah-hash-table (tests/lisp/ch-benchmark.lsp)
#   make benchmark                 les trois moteurs -> build/bench-<moteur>.txt
#   make benchmark-clautolisp | benchmark-autocad | benchmark-bricscad
#   make benchmark-report          tables org (stdout) depuis build/bench-*.txt
# Sous clautolisp, ch- tourne sur le backend de référence (pur Lisp) : ses
# chiffres ne mesurent PAS la DLL.
# ---------------------------------------------------------------------
BENCH_ALFE_TIMEOUT ?= 900
BENCH_COMMON = -l ../autolisp-vector/src/autolisp-vector.lsp \
	-l ../autolisp-hash-table/src/autolisp-hash-table.lsp \
	-l src/lisp/csharp-hash-table.lsp
CAD_BENCH_COMMON = $(subst -l ,-l $(CURDIR)/,$(BENCH_COMMON)) \
	-l $(CURDIR)/tests/lisp/ch-benchmark.lsp

.PHONY: benchmark benchmark-clautolisp benchmark-autocad benchmark-bricscad benchmark-report

benchmark: benchmark-clautolisp benchmark-autocad benchmark-bricscad

benchmark-clautolisp:
	@mkdir -p build
	BENCH_ENGINE=clautolisp BENCH_OUTFILE="$(WINDIR)/build/bench-clautolisp.txt" \
	  $(CLAUTOLISP) -norc --dialect lax -q $(BENCH_COMMON) \
	  -l src/lisp/ch-reference-backend.lsp -l tests/lisp/ch-benchmark.lsp \
	  -x '(C:BENCH)' -x '(quit)'

benchmark-autocad: build-acad
	@mkdir -p build
	CH_DLL="$(DLL_ACAD)" BENCH_ENGINE=autocad BENCH_OUTFILE="$(WINDIR)/build/bench-autocad.txt" \
	  $(ALFE) --timeout $(BENCH_ALFE_TIMEOUT) -norc --autocad --mode batch -Esource UTF-8 \
	  -l $(CURDIR)/tests/lisp/load-dll.lsp $(CAD_BENCH_COMMON) -x '(C:BENCH)' -q

benchmark-bricscad: build-bricscad
	@mkdir -p build
	CH_DLL="$(DLL_BRICSCAD)" BENCH_ENGINE=bricscad BENCH_OUTFILE="$(WINDIR)/build/bench-bricscad.txt" \
	  $(ALFE) --timeout $(BENCH_ALFE_TIMEOUT) -norc --bricscad --mode batch -Esource UTF-8 \
	  -l $(CURDIR)/tests/lisp/load-dll.lsp $(CAD_BENCH_COMMON) -x '(C:BENCH)' -q

benchmark-report:
	@sh scripts/benchmark-report.sh build/bench-*.txt

# ---------------------------------------------------------------------
# BricsCAD sans EPURE : le profil courant de BricsCAD est « Epure » (il fait
# échouer le démarrage sous alfe : « Bitmap lookup size ») ; on lance donc
# bricscad.exe V25 fr_FR avec un autre profil, sans toucher au registre.
#   BRICSCAD_PROFILE=Default (défaut) ; vide : profil courant de l'utilisateur.
# ---------------------------------------------------------------------
BRICSCAD_PROFILE ?= Default
ifneq ($(BRICSCAD_PROFILE),)
BRICSCAD_LAUNCHER = $(WINDIR)/build/bricscad-launcher.cmd
build/bricscad-launcher.cmd: Makefile
	@mkdir -p build
	@printf '@"%s\\bricscad.exe" /p %s %%*\r\n' "$(BRICSCAD_DIR)" "$(BRICSCAD_PROFILE)" > $@
test-bricscad test-load-bricscad benchmark-bricscad: build/bricscad-launcher.cmd
test-bricscad test-load-bricscad benchmark-bricscad: export BRICSCAD_EXE = $(BRICSCAD_LAUNCHER)
endif
