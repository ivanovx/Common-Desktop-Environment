MAINTAINERCLEANFILES = Makefile.in

SUBDIRS = backdrops icons dsdm dtmail dtpad dtfile dtwm dtlogin		\
        dtsession dthello dtstyle dtexec dtdbcache dticon dtterm	\
        dtcalc dtaction dtspcd dtscreen dtksh dtcm dtsearchpath		\
        dtappbuilder palettes dtappintegrate dtprintegrate dtconfig	\
        dtcreate dtprintinfo fontaliases dtdspmsg ttsnoop dtimsstart	\
        dtpdm dtsr dtpdmd dtinfo types tttypes util dtopen localized	\
        dthelp dtdocbook

swift_srcdir = $(abs_top_srcdir)/../ude
swift_wm_srcdir = $(abs_top_srcdir)/../motif
swift_icon_srcdir = $(abs_top_srcdir)/../programs/dticon-swift
swift_builddir = $(abs_top_builddir)/swift-build
global_icon_categories = actions categories devices emblems emotes mimetypes places status
global_svg_icons = $(foreach category,$(global_icon_categories),$(wildcard $(swift_icon_srcdir)/icons/$(category)/*.svg))
swift_sources = $(wildcard $(swift_srcdir)/dtfile-swift/Package.swift \
	$(swift_srcdir)/dtfile-swift/Package.resolved $(swift_srcdir)/dtfile-swift/Sources/*/* \
	$(swift_srcdir)/dtpad-swift/Package.swift \
	$(swift_srcdir)/dtpad-swift/Package.resolved $(swift_srcdir)/dtpad-swift/Sources/*/* \
	$(swift_srcdir)/dtpanel-swift/Package.swift \
	$(swift_srcdir)/dtpanel-swift/Package.resolved $(swift_srcdir)/dtpanel-swift/Sources/*/* \
	$(swift_srcdir)/dtsession-swift/Package.swift \
	$(swift_srcdir)/dtsession-swift/Package.resolved $(swift_srcdir)/dtsession-swift/Sources/*/* \
	$(swift_srcdir)/dtsession-swift/Sources/*/*/* \
	$(swift_srcdir)/dtpanel-swift/Sources/*/*/* \
	$(swift_wm_srcdir)/Package.swift $(swift_wm_srcdir)/Package.resolved \
	$(swift_wm_srcdir)/Sources/CX11/* \
	$(swift_wm_srcdir)/Sources/CSMBridge/* \
	$(swift_wm_srcdir)/Sources/Dtwm/*.swift $(swift_wm_srcdir)/Sources/DtwmCore/*.swift \
	$(swift_icon_srcdir)/Package.swift $(swift_icon_srcdir)/Sources/*/* \
	$(swift_icon_srcdir)/Sources/*/*/* $(global_svg_icons))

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
	$(SWIFT) build -c release $(swift_link_flags) --package-path "$(swift_icon_srcdir)" --scratch-path "$(swift_builddir)/dticon"
	$(SWIFT) build -c release $(swift_link_flags) --package-path "$(swift_srcdir)/dtsession-swift" --scratch-path "$(swift_builddir)/dtsession"
	$(SWIFT) build -c release --product mwm-swift $(swift_link_flags) --package-path "$(swift_wm_srcdir)" --scratch-path "$(swift_builddir)/dtwm"
	$(SWIFT) build -c release --product dtwm-swift $(swift_link_flags) --package-path "$(swift_wm_srcdir)" --scratch-path "$(swift_builddir)/dtwm"
	touch "$@"

swift-check:
	$(SWIFT) test --package-path "$(swift_srcdir)/dtfile-swift" --scratch-path "$(swift_builddir)/dtfile-tests"
	$(SWIFT) test --package-path "$(swift_srcdir)/dtpad-swift" --scratch-path "$(swift_builddir)/dtpad-tests"
	$(SWIFT) test --package-path "$(swift_srcdir)/dtpanel-swift" --scratch-path "$(swift_builddir)/dtpanel-tests"

# Make install usable on its own as well as after make: ensure all Swift
# products exist before the hook copies them into the installation tree.
install-exec-hook: swift-applications
	@for app in dtfile dtfile_copy dtpad dtpanel; do \
		case $$app in dtfile_copy) package=dtfile ;; *) package=$$app ;; esac; \
		test -x "$(swift_builddir)/$$package/release/$$app" || \
			{ echo "Missing Swift application $$app; run make before make install" >&2; exit 1; }; \
	done
	test -x "$(swift_builddir)/dtwm/release/dtwm-swift" || \
		{ echo "Missing Swift window manager dtwm-swift; run make before make install" >&2; exit 1; }
	test -x "$(swift_builddir)/dtwm/release/mwm-swift" || \
		{ echo "Missing Swift Motif window manager mwm-swift; run make before make install" >&2; exit 1; }
	test -x "$(swift_builddir)/dticon/release/dticon-swift" || \
		{ echo "Missing Swift icon editor dticon-swift; run make before make install" >&2; exit 1; }
	test -x "$(swift_builddir)/dtsession/release/dtsession-swift" || \
		{ echo "Missing Swift session manager dtsession-swift; run make before make install" >&2; exit 1; }
	$(MKDIR_P) "$(DESTDIR)$(bindir)"
	$(INSTALL_PROGRAM) "$(swift_builddir)/dtfile/release/dtfile" "$(DESTDIR)$(bindir)/dtfile"
	$(INSTALL_PROGRAM) "$(swift_builddir)/dtfile/release/dtfile_copy" "$(DESTDIR)$(bindir)/dtfile_copy"
	$(INSTALL_PROGRAM) "$(swift_builddir)/dtpad/release/dtpad" "$(DESTDIR)$(bindir)/dtpad"
	$(INSTALL_PROGRAM) "$(swift_builddir)/dtpanel/release/dtpanel" "$(DESTDIR)$(bindir)/dtpanel"
	$(INSTALL_PROGRAM) "$(swift_builddir)/dticon/release/dticon-swift" "$(DESTDIR)$(bindir)/dticon-swift"
	$(INSTALL_PROGRAM) "$(swift_builddir)/dtwm/release/dtwm-swift" "$(DESTDIR)$(bindir)/dtwm-swift"
	$(INSTALL_PROGRAM) "$(swift_builddir)/dtwm/release/mwm-swift" "$(DESTDIR)$(bindir)/mwm-swift"
	$(INSTALL_PROGRAM) "$(swift_builddir)/dtsession/release/dtsession-swift" "$(DESTDIR)$(bindir)/dtsession-swift"

uninstall-hook:
	rm -f "$(DESTDIR)$(bindir)/dtfile" "$(DESTDIR)$(bindir)/dtfile_copy" \
		"$(DESTDIR)$(bindir)/dtpad" "$(DESTDIR)$(bindir)/dtpanel" \
		"$(DESTDIR)$(bindir)/dtwm-swift" "$(DESTDIR)$(bindir)/mwm-swift" \
		"$(DESTDIR)$(bindir)/dtsession-swift" "$(DESTDIR)$(bindir)/dticon-swift"
	@set -e; iconroot="$(DESTDIR)$(CDE_DATA_TOP)/appconfig/icons/C"; \
	for icon in $(global_svg_icons); do \
		rel="$${icon#$(swift_icon_srcdir)/icons/}"; \
		rm -f "$$iconroot/$$rel"; \
	done

install-data-hook:
	-if [ $(CDE_INSTALLATION_TOP)/bin != $(bindir) ];then \
		cd $(DESTDIR)$(CDE_INSTALLATION_TOP) && $(LN_S) $(bindir) bin ; fi
	@set -e; iconroot="$(DESTDIR)$(CDE_DATA_TOP)/appconfig/icons/C"; \
	for category in $(global_icon_categories); do \
		$(MKDIR_P) "$$iconroot/$$category"; \
		for icon in "$(swift_icon_srcdir)/icons/$$category"/*.svg; do \
			test -f "$$icon" || continue; \
			$(INSTALL_DATA) "$$icon" "$$iconroot/$$category/"; \
		done; \
	done
