MAINTAINERCLEANFILES = Makefile.in

applicationsdir = $(datadir)/applications
dist_applications_DATA = dtterm.desktop

CPP_TARGETS = dtterm.ti Dtterm.ad

BUILT_SOURCES = $(CPP_TARGETS)
CLEANFILES = $(CPP_TARGETS)

cfgdir = $(CDE_INSTALLATION_TOP)/config
dist_cfg_DATA = dtterm.ti

Dtterm.ad: Dtterm.ad.src
	$(RM) $@
	$(GENCPP) -P -DXCOMM=# $< > $@

dtterm.ti: terminfoChecklist
	$(RM) $@
	CPP="$(GENCPP)" $(SHELL) terminfoCreate < terminfoChecklist > $@

install-exec-hook:
	@TIC@ dtterm.ti
