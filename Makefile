EMACS      ?= emacs
EMACSFLAGS ?=

XDG_CACHE_HOME ?= $(HOME)/.cache
GHOSTEL_REPO   ?= https://github.com/kiennq/ghostel.git
GHOSTEL_REF    ?= main
GHOSTEL_DIR    ?= $(firstword $(wildcard $(HOME)/.emacs.d/lib/ghostel) $(wildcard $(XDG_CACHE_HOME)/ghostel) $(XDG_CACHE_HOME)/ghostel)
UNAME := $(shell uname 2>/dev/null)
ifeq ($(OS),Windows_NT)
  GHOSTEL_MODULE_SUFFIX := .dll
else ifeq ($(UNAME),Darwin)
  GHOSTEL_MODULE_SUFFIX := .dylib
else
  GHOSTEL_MODULE_SUFFIX := .so
endif
GHOSTEL_SOURCE := $(GHOSTEL_DIR)/lisp/ghostel.el
# `zig build --prefix .` installs the runtime bundle in GHOSTEL_DIR/bin.
GHOSTEL_NATIVE_DIR ?= $(GHOSTEL_DIR)/bin
GHOSTEL_NATIVE_MODULE := $(GHOSTEL_NATIVE_DIR)/ghostel-module$(GHOSTEL_MODULE_SUFFIX)
GHOSTEL_LOADER_MODULE := $(GHOSTEL_NATIVE_DIR)/dyn-loader-module$(GHOSTEL_MODULE_SUFFIX)
GHOSTEL_NATIVE_MANIFEST := $(GHOSTEL_NATIVE_DIR)/ghostel-module.json
GHOSTEL_NATIVE_DIR_FORWARD := $(subst \,/,$(GHOSTEL_NATIVE_DIR))
CONSULT_DIR    ?= $(firstword $(wildcard $(HOME)/.emacs.d/lib/consult) $(XDG_CACHE_HOME)/consult)
COMPAT_DIR     ?= $(firstword $(wildcard $(HOME)/.emacs.d/lib/compat) $(XDG_CACHE_HOME)/compat)
LINT_ELPA_DIR  ?= $(XDG_CACHE_HOME)/rexel-lint-elpa
LINT_DEPS_STAMP := $(LINT_ELPA_DIR)/.deps-installed

LOAD_PATH = -L "$(GHOSTEL_DIR)/lisp" -L lisp
CONSULT_LOAD_PATH = $(LOAD_PATH) -L "$(COMPAT_DIR)" -L "$(CONSULT_DIR)" -L extensions/consult-rexel
CONSULT_REXEL = extensions/consult-rexel/consult-rexel
REXEL         = lisp/rexel
REXEL_PROJECT = lisp/rexel-project
REXEL_TRANSFER = lisp/rexel-transfer
REXEL_FORWARD = lisp/rexel-port-forward
REXEL_SSH     = lisp/rexel-ssh

# ghostel's internal symbols that the packages may use.
GHOSTEL_INTERNALS =

.PHONY: all byte-compile test test-consult lint package-lint checkdoc ghostel-check ghostel-native-check ghostel-internals clean

all: byte-compile test test-consult lint

# GHOSTEL_DIR is a location override.  Existing checkouts are used as-is.
# GHOSTEL_REPO and GHOSTEL_REF may be overridden together for paired work.
$(GHOSTEL_SOURCE):
	@if [ -e "$(GHOSTEL_DIR)" ]; then \
		echo "GHOSTEL_DIR=$(GHOSTEL_DIR) exists but lacks lisp/ghostel.el; set GHOSTEL_DIR to a matching checkout or use GHOSTEL_REPO/GHOSTEL_REF for paired work" >&2; \
		exit 1; \
	fi
	@mkdir -p "$(dir $(GHOSTEL_DIR))"
	@git clone --depth 1 --branch "$(GHOSTEL_REF)" "$(GHOSTEL_REPO)" "$(GHOSTEL_DIR)"
	@test -f "$@" || { echo "matching Ghostel source lacks lisp/ghostel.el: $(GHOSTEL_REPO) $(GHOSTEL_REF)" >&2; exit 1; }

ghostel-check: $(GHOSTEL_SOURCE)
	@test -f "$(GHOSTEL_SOURCE)"

ghostel-native-check: $(GHOSTEL_SOURCE)
	@test -f "$(GHOSTEL_NATIVE_MODULE)" || { echo "matching Ghostel native module is missing $(GHOSTEL_NATIVE_MODULE); build it from $(GHOSTEL_DIR) with zig build --prefix . -Doptimize=ReleaseFast -Dcpu=baseline" >&2; exit 1; }
	@test -f "$(GHOSTEL_LOADER_MODULE)" || { echo "matching Ghostel native loader is missing $(GHOSTEL_LOADER_MODULE); build it from $(GHOSTEL_DIR) with zig build --prefix . -Doptimize=ReleaseFast -Dcpu=baseline" >&2; exit 1; }
	@test -f "$(GHOSTEL_NATIVE_MANIFEST)" || { echo "matching Ghostel native manifest is missing $(GHOSTEL_NATIVE_MANIFEST); build it from $(GHOSTEL_DIR) with zig build --prefix . -Doptimize=ReleaseFast -Dcpu=baseline" >&2; exit 1; }
	@$(EMACS) --batch $(EMACSFLAGS) -Q $(LOAD_PATH) \
		--eval "(setq ghostel-module-directory \"$(GHOSTEL_NATIVE_DIR_FORWARD)\" ghostel-module-auto-install nil)" \
		--eval "(progn (require 'ghostel) (ghostel-ensure-module) (unless (and (fboundp 'ghostel-open-connection) (fboundp 'ghostel-connection-send) (fboundp 'ghostel-connection-close) (fboundp 'ghostel-open-terminal) (fboundp 'ghostel-terminal-ack) (fboundp 'ghostel-terminal-close)) (error \"Matching Ghostel native module does not provide the generic connection and terminal APIs\")))"

$(REXEL_TRANSFER).elc: $(REXEL_TRANSFER).el | ghostel-check
	$(EMACS) --batch $(EMACSFLAGS) -Q $(LOAD_PATH) \
		--eval "(setq byte-compile-error-on-warn t)" -f batch-byte-compile $<

$(REXEL_FORWARD).elc: $(REXEL_FORWARD).el $(REXEL_TRANSFER).elc | ghostel-check
	$(EMACS) --batch $(EMACSFLAGS) -Q $(LOAD_PATH) \
		--eval "(setq byte-compile-error-on-warn t)" -f batch-byte-compile $<

$(REXEL_SSH).elc: $(REXEL_SSH).el | ghostel-check
	$(EMACS) --batch $(EMACSFLAGS) -Q $(LOAD_PATH) \
		--eval "(setq byte-compile-error-on-warn t)" -f batch-byte-compile $<

$(REXEL).elc: $(REXEL).el $(REXEL_TRANSFER).elc $(REXEL_FORWARD).elc $(REXEL_SSH).elc | ghostel-check
	$(EMACS) --batch $(EMACSFLAGS) -Q $(LOAD_PATH) \
		--eval "(setq byte-compile-error-on-warn t)" -f batch-byte-compile $<

$(REXEL_PROJECT).elc: $(REXEL_PROJECT).el $(REXEL).elc
	$(EMACS) --batch $(EMACSFLAGS) -Q $(LOAD_PATH) \
		--eval "(setq byte-compile-error-on-warn t)" -f batch-byte-compile $<

$(CONSULT_DIR):
	git clone --depth 1 https://github.com/minad/consult.git "$@"

$(COMPAT_DIR):
	git clone --depth 1 https://github.com/emacs-compat/compat.git "$@"

$(CONSULT_REXEL).elc: $(CONSULT_REXEL).el $(REXEL).elc $(REXEL_PROJECT).elc | $(CONSULT_DIR) $(COMPAT_DIR)
	$(EMACS) --batch $(EMACSFLAGS) -Q $(CONSULT_LOAD_PATH) \
		--eval "(setq byte-compile-error-on-warn t)" -f batch-byte-compile $<

byte-compile: $(REXEL).elc $(REXEL_TRANSFER).elc $(REXEL_FORWARD).elc $(REXEL_SSH).elc $(REXEL_PROJECT).elc $(CONSULT_REXEL).elc

test: $(REXEL).elc $(REXEL_PROJECT).elc | ghostel-native-check
	$(EMACS) --batch $(EMACSFLAGS) -Q $(LOAD_PATH) -L test \
		--eval "(setq ghostel-module-directory \"$(GHOSTEL_NATIVE_DIR_FORWARD)\" ghostel-module-auto-install nil)" \
		-l ert -l test/rexel-test.el -l test/rexel-transfer-test.el \
		-l test/rexel-port-forward-test.el \
		-l test/rexel-ssh-test.el \
		-l test/rexel-project-test.el \
		-f ert-run-tests-batch-and-exit

test-consult: $(CONSULT_REXEL).elc
	$(EMACS) --batch $(EMACSFLAGS) -Q $(CONSULT_LOAD_PATH) \
		--eval "(setq ghostel-module-directory \"$(GHOSTEL_NATIVE_DIR_FORWARD)\" ghostel-module-auto-install nil)" \
		-l ert -l test/consult-rexel-test.el -f ert-run-tests-batch-and-exit

lint: byte-compile package-lint checkdoc ghostel-internals

$(LINT_DEPS_STAMP): Makefile | ghostel-check
	$(EMACS) --batch $(EMACSFLAGS) -Q \
		-L "$(GHOSTEL_DIR)/lisp" \
		--eval "(setq package-user-dir \"$(LINT_ELPA_DIR)\")" \
		--eval "(package-initialize)" \
		--eval "(package-refresh-contents)" \
		--eval "(package-install 'package-lint)" \
		--eval "(package-install 'consult)" \
		--eval "(package-install-file (expand-file-name \"$(GHOSTEL_DIR)/lisp/ghostel.el\"))" \
		--eval "(package-install-file (expand-file-name \"$(REXEL).el\"))"
	@touch $@

package-lint: $(LINT_DEPS_STAMP) $(REXEL).el $(REXEL_TRANSFER).el $(REXEL_FORWARD).el $(REXEL_SSH).el $(REXEL_PROJECT).el $(CONSULT_REXEL).el
	$(EMACS) --batch $(EMACSFLAGS) -Q \
		--eval "(setq package-user-dir \"$(LINT_ELPA_DIR)\")" \
		--eval "(package-initialize)" \
		--eval "(require 'package-lint)" \
		--eval "(setq package-lint-main-file \"$(REXEL).el\")" \
		-f package-lint-batch-and-exit $(REXEL).el $(REXEL_TRANSFER).el $(REXEL_FORWARD).el $(REXEL_SSH).el $(REXEL_PROJECT).el
	$(EMACS) --batch $(EMACSFLAGS) -Q \
		--eval "(setq package-user-dir \"$(LINT_ELPA_DIR)\")" \
		--eval "(package-initialize)" \
		--eval "(require 'package-lint)" \
		-f package-lint-batch-and-exit $(CONSULT_REXEL).el

checkdoc: $(REXEL).el $(REXEL_TRANSFER).el $(REXEL_FORWARD).el $(REXEL_SSH).el $(REXEL_PROJECT).el $(CONSULT_REXEL).el
	$(EMACS) --batch $(EMACSFLAGS) -Q \
		--eval "(require 'checkdoc)" \
		--eval "(let ((sentence-end-double-space nil) \
		              (checkdoc-verb-check-experimental-flag nil) \
		              (ok t)) \
		  (ignore-errors (kill-buffer \"*Warnings*\")) \
		  (let ((inhibit-message t)) \
		    (checkdoc-file \"$(REXEL).el\") \
		    (checkdoc-file \"$(REXEL_TRANSFER).el\") \
		    (checkdoc-file \"$(REXEL_FORWARD).el\") \
		    (checkdoc-file \"$(REXEL_SSH).el\") \
		    (checkdoc-file \"$(REXEL_PROJECT).el\") \
		    (checkdoc-file \"$(CONSULT_REXEL).el\")) \
		  (when (get-buffer \"*Warnings*\") \
		    (setq ok nil) \
		    (with-current-buffer \"*Warnings*\" (message \"%s\" (buffer-string)))) \
		  (unless ok (kill-emacs 1)))"

ghostel-internals: $(REXEL).el $(REXEL_TRANSFER).el $(REXEL_FORWARD).el $(REXEL_SSH).el $(REXEL_PROJECT).el $(CONSULT_REXEL).el | ghostel-check
	@found=$$(grep -noE 'ghostel(-[a-z0-9]+)*--[A-Za-z0-9*?/<>=!+_:%&~^-]+' $^); \
	[ $$? -le 1 ] || exit 2; \
	other=$$(printf '%s\n' "$$found" | awk -F: -v allowed='$(GHOSTEL_INTERNALS)' \
	    'BEGIN { split(allowed, a, " "); for (i in a) ok[a[i]] } \
	     $$NF != "" && !($$NF in ok)'); \
	if [ -n "$$other" ]; then \
	  printf '%s\n' "$$other" "ghostel internals in use; see GHOSTEL_INTERNALS"; \
	  exit 1; \
	fi

clean:
	rm -f $(REXEL).elc $(REXEL_TRANSFER).elc $(REXEL_FORWARD).elc $(REXEL_SSH).elc $(REXEL_PROJECT).elc $(CONSULT_REXEL).elc
