MAINTAINERCLEANFILES = Makefile.in

SUBDIRS = en_US.UTF-8

if GERMAN
SUBDIRS += de_DE.UTF-8
endif

if FRENCH
SUBDIRS += fr_FR.UTF-8
endif

if SPANISH
SUBDIRS += es_ES.UTF-8
endif

if ITALIAN
SUBDIRS += it_IT.UTF-8
endif

if JAPANESE
SUBDIRS += ja_JP.UTF-8
endif

# Preserve a real manual directory even when its configured paths use
# different spellings. An existing compatibility symlink can be replaced.
install-data-hook:
	if test "$(CDE_INSTALLATION_TOP)/man" = "$(mandir)"; then \
		exit 0; \
	fi; \
	compat="$(DESTDIR)$(CDE_INSTALLATION_TOP)/man"; \
	if test -d "$$compat" && test ! -L "$$compat" && \
	    compat_dir=$$(cd -P "$$compat" && pwd -P) && \
	    man_dir=$$(cd -P "$(DESTDIR)$(mandir)" && pwd -P) && \
	    test "$$compat_dir" = "$$man_dir"; then \
		exit 0; \
	fi; \
	$(RM) "$$compat" && \
	cd "$(DESTDIR)$(CDE_INSTALLATION_TOP)" && $(LN_S) "$(mandir)" man
