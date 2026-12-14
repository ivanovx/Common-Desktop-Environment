MAINTAINERCLEANFILES = Makefile.in

SUBDIRS = backdrops icons dsdm dtmail dtpad dtfile dtwm dtlogin		\
        dtsession dthello dtstyle dtexec dtdbcache dticon dtterm	\
        dtcalc dtaction dtspcd dtscreen dtksh dtcm dtsearchpath		\
        dtappbuilder palettes dtappintegrate dtprintegrate dtconfig	\
        dtcreate dtprintinfo fontaliases dtdspmsg ttsnoop dtimsstart	\
        dtpdm dtsr dtpdmd dtinfo types tttypes util dtopen localized	\
        dthelp dtdocbook

swift_srcdir = $(abs_top_srcdir)/../ude
swift_builddir = $(abs_top_builddir)/swift-build
swift_sources = $(wildcard $(swift_srcdir)/dtfile-swift/Package.swift \
	$(swift_srcdir)/dtfile-swift/Package.resolved $(swift_srcdir)/dtfile-swift/Sources/*/* \
	$(swift_srcdir)/dtpad-swift/Package.swift \
	$(swift_srcdir)/dtpad-swift/Package.resolved $(swift_srcdir)/dtpad-swift/Sources/*/* \
	$(swift_srcdir)/dtpanel-swift/Package.swift \
	$(swift_srcdir)/dtpanel-swift/Package.resolved $(swift_srcdir)/dtpanel-swift/Sources/*/*)

if LINUX
swift_link_flags = -Xswiftc -static-stdlib
endif

.PHONY: swift-applications swift-check
all-local: swift-applications
check-local: swift-check

swift-applications: $(swift_builddir)/.built

$(swift_builddir)/.built: $(swift_sources)
	$(SWIFT) build -c release $(swift_link_flags) --package-path "$(swift_srcdir)/dtfile-swift" --scratch-path "$(swift_builddir)/dtfile"
	$(SWIFT) build -c release $(swift_link_flags) --package-path "$(swift_srcdir)/dtpad-swift" --scratch-path "$(swift_builddir)/dtpad"
	$(SWIFT) build -c release $(swift_link_flags) --package-path "$(swift_srcdir)/dtpanel-swift" --scratch-path "$(swift_builddir)/dtpanel"
	touch "$@"

swift-check:
	$(SWIFT) test --package-path "$(swift_srcdir)/dtfile-swift" --scratch-path "$(swift_builddir)/dtfile-tests"
	$(SWIFT) test --package-path "$(swift_srcdir)/dtpad-swift" --scratch-path "$(swift_builddir)/dtpad-tests"
	$(SWIFT) test --package-path "$(swift_srcdir)/dtpanel-swift" --scratch-path "$(swift_builddir)/dtpanel-tests"

install-exec-hook:
	@for app in dtfile dtfile_copy dtpad dtpanel; do \
		case $$app in dtfile_copy) package=dtfile ;; *) package=$$app ;; esac; \
		test -x "$(swift_builddir)/$$package/release/$$app" || \
			{ echo "Missing Swift application $$app; run make before make install" >&2; exit 1; }; \
	done
	$(MKDIR_P) "$(DESTDIR)$(bindir)"
	$(INSTALL_PROGRAM) "$(swift_builddir)/dtfile/release/dtfile" "$(DESTDIR)$(bindir)/dtfile"
	$(INSTALL_PROGRAM) "$(swift_builddir)/dtfile/release/dtfile_copy" "$(DESTDIR)$(bindir)/dtfile_copy"
	$(INSTALL_PROGRAM) "$(swift_builddir)/dtpad/release/dtpad" "$(DESTDIR)$(bindir)/dtpad"
	$(INSTALL_PROGRAM) "$(swift_builddir)/dtpanel/release/dtpanel" "$(DESTDIR)$(bindir)/dtpanel"

uninstall-hook:
	rm -f "$(DESTDIR)$(bindir)/dtfile" "$(DESTDIR)$(bindir)/dtfile_copy" \
		"$(DESTDIR)$(bindir)/dtpad" "$(DESTDIR)$(bindir)/dtpanel"

install-data-hook:
	-if [ $(CDE_INSTALLATION_TOP)/bin != $(bindir) ];then \
		cd $(DESTDIR)$(CDE_INSTALLATION_TOP) && $(LN_S) $(bindir) bin ; fi
