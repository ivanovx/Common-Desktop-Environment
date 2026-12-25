MAINTAINERCLEANFILES = Makefile.in

fontaliasesconfdir = $(sysconfdir)/$(PACKAGE_TARNAME)/fontaliases
fontaliasesdatadir = $(pkgdatadir)/fontaliases

BUILT_SOURCES = dtinfo.pcf.gz fonts.dir
# fixed.alias and mixed.alias were made by the C program mk_fonts_alias
# (without and with the argument 1); they are data now.
fontaliasesdata_DATA = $(BUILT_SOURCES) fixed.alias mixed.alias
CLEANFILES = $(BUILT_SOURCES)

if MISC_FIXED
FONTS_ALIAS = fixed.alias
else
FONTS_ALIAS = mixed.alias
endif

dtinfo.pcf.gz: dtinfo.bdf
	$(RM) $@
	$(BDFTOPCF) -t $< |$(GZIP) > $@

fonts.dir: dtinfo.pcf.gz
	$(MKFONTDIR) -x bdf .

install-data-hook:
	$(MKDIR_P) $(DESTDIR)$(fontaliasesconfdir)
	$(CP) $(DESTDIR)$(fontaliasesdatadir)/$(FONTS_ALIAS) $(DESTDIR)$(fontaliasesconfdir)/fonts.alias
