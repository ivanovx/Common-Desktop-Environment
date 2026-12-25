MAINTAINERCLEANFILES = Makefile.in

SUBDIRS = icons session-files \
	palettes dtprintegrate fontaliases \
	types tttypes dtopen localized

swift_wm_srcdir = $(abs_top_srcdir)/../libs/motif
swift_programs_srcdir = $(abs_top_srcdir)/../programs
swift_icon_srcdir = $(abs_top_srcdir)/../programs/dticon-swift
swift_pam_srcdir = $(abs_top_srcdir)/../libs/pam-swift
swift_tooltalk_srcdir = $(abs_top_srcdir)/../libs/tt-swift
swift_services_srcdir = $(abs_top_srcdir)/../libs/dtsvc-swift
swift_panel_core_srcdir = $(abs_top_srcdir)/../libs/dtpanel-core-swift
swift_terminal_srcdir = $(abs_top_srcdir)/../programs/dtterm-swift
swift_session_srcdir = $(swift_programs_srcdir)/dtsession-swift
swift_session_config = $(swift_session_srcdir)/dtsession-swift.resources
# The login manager, its login screen and the XDMCP chooser. They replace the C
# programs; their scripts and settings are in utils/ (see session-files/).
swift_login_srcdir = $(swift_programs_srcdir)/dtlogin-swift
swift_login_programs = dtlogin dtgreet dtchooser
# The small programs: dtaction, dtexec, ... They replace the C programs.
# dtappgather makes directories in CDE_LOGFILES_TOP and is setuid root.
swift_tools_srcdir = $(swift_programs_srcdir)/dttools-swift
swift_tools_programs = dtaction dtexec dtdbcache dtdspmsg dtsearchpath dtappgather dttypes
swift_builddir = $(abs_top_builddir)/swift-build
# Desktop programs in programs/<name>-swift, each with one executable of
# that name. They replaced the C programs of the same names.
swift_desktop_programs = dtstyle dtscreen dthello dtcalc dtcreate dtprintinfo dtpdm dtcm
# More executables of these packages: package:program.
swift_desktop_tools = dtcm:dtcm_insert dtcm:dtcm_delete dtcm:dtcm_lookup
# The Swift ToolTalk (libs/tt-swift), installed with a -swift suffix. lib/tt
# builds it; the C programs link with its libtt-swift.so.
swift_tooltalk_programs = ttsession-swift rpc.ttdbserver-swift tt_type_comp-swift \
	ttauth-swift tttrace-swift tttar-swift ttdbck-swift \
	ttcp-swift ttmv-swift ttrm-swift ttrmdir-swift
# Desktop backgrounds. The whole collection is about 700 MB, so only a
# selection is installed; "make install SWIFT_WALLPAPERS=all" takes them all.
swift_wallpaper_srcdir = $(abs_top_srcdir)/../assets/wallpapers
SWIFT_WALLPAPERS = default.jpg explorer_green_day.jpg explorer_orange_sunset.jpg \
	northern-night.jpg mountain-with-snow.jpg lake-mcdonald.jpg nature.jpg \
	fantasy-mountain2.jpg lofoten1.jpg sand-dunes.jpg deer_and_sunset.jpg \
	stars-as-minimal.jpg blackhole.jpg space-city.jpg orange-desert.jpg \
	frequency.jpg dunes-sun.jpg sunset_layers.png minimal-boxes.jpg tree.jpg
global_icon_categories = actions categories devices emblems emotes mimetypes places status
global_svg_icons = $(foreach category,$(global_icon_categories),$(wildcard $(swift_icon_srcdir)/icons/$(category)/*.svg))
swift_sources = $(wildcard $(swift_programs_srcdir)/dtfile-swift/Package.swift \
	$(swift_programs_srcdir)/dtfile-swift/Package.resolved $(swift_programs_srcdir)/dtfile-swift/Sources/*/* \
	$(swift_programs_srcdir)/dtpad-swift/Package.swift \
	$(swift_programs_srcdir)/dtpad-swift/Package.resolved $(swift_programs_srcdir)/dtpad-swift/Sources/*/* \
	$(swift_programs_srcdir)/dtpanel-swift/Package.swift \
	$(swift_programs_srcdir)/dtpanel-swift/Package.resolved $(swift_programs_srcdir)/dtpanel-swift/Sources/*/* \
	$(swift_session_srcdir)/Package.swift \
	$(swift_session_srcdir)/Package.resolved $(swift_session_config) $(swift_session_srcdir)/Sources/*/* \
	$(swift_session_srcdir)/Sources/*/*/* \
	$(swift_login_srcdir)/Package.swift $(swift_login_srcdir)/Sources/*/* \
	$(swift_tools_srcdir)/Package.swift $(swift_tools_srcdir)/Sources/*/* \
	$(swift_programs_srcdir)/dtpanel-swift/Sources/*/*/* \
	$(swift_wm_srcdir)/Sources/MotifTheme/WindowPalette.swift \
	$(swift_panel_core_srcdir)/Package.swift $(swift_panel_core_srcdir)/Sources/*/* \
	$(swift_panel_core_srcdir)/Sources/*/*/* \
	$(swift_wm_srcdir)/Package.swift $(swift_wm_srcdir)/Package.resolved \
	$(swift_wm_srcdir)/Sources/CX11/* \
	$(swift_wm_srcdir)/Sources/CSMBridge/* \
	$(swift_wm_srcdir)/Sources/MotifTheme/*.swift \
	$(swift_wm_srcdir)/Sources/Dtwm/*/*.swift $(swift_wm_srcdir)/Sources/DtwmCore/*/*.swift \
	$(swift_wm_srcdir)/Sources/MotifX11/*.swift $(swift_wm_srcdir)/Sources/MotifGraphics/*.swift \
	$(swift_wm_srcdir)/Sources/MotifControls/*.swift $(swift_wm_srcdir)/Sources/CXext/* \
	$(swift_wm_srcdir)/Sources/MotifDtSvc/*.swift \
	$(swift_services_srcdir)/Package.swift $(swift_services_srcdir)/Sources/*/*.swift \
	$(swift_wm_srcdir)/Sources/MotifDesktop/*.swift $(swift_wm_srcdir)/Sources/CCairo/* \
	$(swift_icon_srcdir)/Package.swift $(swift_icon_srcdir)/Sources/*/* \
	$(swift_icon_srcdir)/Sources/*/*/* \
	$(swift_pam_srcdir)/Package.swift $(swift_pam_srcdir)/Sources/*/*.swift \
	$(swift_pam_srcdir)/Sources/CPAM/*.c $(swift_pam_srcdir)/Sources/CPAM/include/*.h \
	$(swift_pam_srcdir)/Include/security/* \
	$(swift_tooltalk_srcdir)/Package.swift $(swift_tooltalk_srcdir)/Sources/*/*.swift \
	$(swift_tooltalk_srcdir)/Sources/TttkConstants/*.c $(swift_tooltalk_srcdir)/Sources/TttkConstants/include/*.h \
	$(swift_terminal_srcdir)/Package.swift $(swift_terminal_srcdir)/Sources/*/*.swift \
	$(swift_terminal_srcdir)/SwiftSystem/* $(swift_terminal_srcdir)/SwiftPango/* \
	$(swift_terminal_srcdir)/SwiftWideChar/*) \
	$(foreach app,$(swift_desktop_programs),$(wildcard $(swift_programs_srcdir)/$(app)-swift/Package.swift \
		$(swift_programs_srcdir)/$(app)-swift/Sources/*/*.swift))

if LINUX
swift_link_flags = -Xswiftc -static-stdlib
endif

.PHONY: swift-applications swift-check
all-local: swift-applications
check-local: swift-check

swift-applications: $(swift_builddir)/.built

$(swift_builddir)/.built: $(swift_sources)
	$(SWIFT) build -c release $(swift_link_flags) --package-path "$(swift_programs_srcdir)/dtfile-swift" --scratch-path "$(swift_builddir)/dtfile"
	$(SWIFT) build -c release $(swift_link_flags) --package-path "$(swift_programs_srcdir)/dtpad-swift" --scratch-path "$(swift_builddir)/dtpad"
	$(SWIFT) build -c release $(swift_link_flags) --package-path "$(swift_programs_srcdir)/dtpanel-swift" --scratch-path "$(swift_builddir)/dtpanel"
	$(SWIFT) build -c release $(swift_link_flags) --package-path "$(swift_icon_srcdir)" --scratch-path "$(swift_builddir)/dticon"
	$(SWIFT) build -c release $(swift_link_flags) --package-path "$(swift_pam_srcdir)" --scratch-path "$(swift_builddir)/pam"
	$(SWIFT) build -c release $(swift_link_flags) --package-path "$(swift_session_srcdir)" --scratch-path "$(swift_builddir)/dtsession"
	$(SWIFT) build -c release $(swift_link_flags) --package-path "$(swift_login_srcdir)" --scratch-path "$(swift_builddir)/dtlogin"
	$(SWIFT) build -c release $(swift_link_flags) --package-path "$(swift_tools_srcdir)" --scratch-path "$(swift_builddir)/dttools"
	$(SWIFT) build -c release $(swift_link_flags) --package-path "$(swift_terminal_srcdir)" --scratch-path "$(swift_builddir)/dtterm"
	$(SWIFT) build -c release --product mwm-swift $(swift_link_flags) --package-path "$(swift_wm_srcdir)" --scratch-path "$(swift_builddir)/dtwm"
	$(SWIFT) build -c release --product dtwm-swift $(swift_link_flags) --package-path "$(swift_wm_srcdir)" --scratch-path "$(swift_builddir)/dtwm"
	@for app in $(swift_desktop_programs); do \
		echo " SWIFT $$app"; \
		$(SWIFT) build -c release $(swift_link_flags) --package-path "$(swift_programs_srcdir)/$$app-swift" --scratch-path "$(swift_builddir)/$$app" || exit 1; \
	done
	touch "$@"

swift-check:
	$(SWIFT) test --package-path "$(swift_programs_srcdir)/dtfile-swift" --scratch-path "$(swift_builddir)/dtfile-tests"
	$(SWIFT) test --package-path "$(swift_programs_srcdir)/dtpad-swift" --scratch-path "$(swift_builddir)/dtpad-tests"
	$(SWIFT) test --package-path "$(swift_panel_core_srcdir)" --scratch-path "$(swift_builddir)/dtpanel-core-tests"
	$(SWIFT) test --package-path "$(swift_session_srcdir)" --scratch-path "$(swift_builddir)/dtsession-tests"
	$(SWIFT) test --package-path "$(swift_services_srcdir)" --scratch-path "$(swift_builddir)/dtsvc-tests"
	$(SWIFT) test --package-path "$(swift_tools_srcdir)" --scratch-path "$(swift_builddir)/dttools-tests"
	$(SWIFT) test --package-path "$(swift_pam_srcdir)" --scratch-path "$(swift_builddir)/pam-tests"
	@for app in $(swift_desktop_programs); do \
		test -d "$(swift_programs_srcdir)/$$app-swift/Tests" || continue; \
		$(SWIFT) test --package-path "$(swift_programs_srcdir)/$$app-swift" --scratch-path "$(swift_builddir)/$$app-tests" || exit 1; \
	done
	$(SWIFT) build --build-tests --package-path "$(swift_login_srcdir)" --scratch-path "$(swift_builddir)/dtlogin-tests"
# The login tests start and signal processes; where the system allows it they
# get a process namespace of their own.
	isolate="unshare -Urpf --mount-proc"; $$isolate true 2>/dev/null || isolate=; \
	$$isolate $(SWIFT) test --skip-build --package-path "$(swift_login_srcdir)" --scratch-path "$(swift_builddir)/dtlogin-tests"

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
	@for app in $(swift_login_programs); do \
		test -x "$(swift_builddir)/dtlogin/release/$$app-swift" || \
			{ echo "Missing Swift login program $$app-swift; run make before make install" >&2; exit 1; }; \
	done
	@for app in $(swift_tools_programs); do \
		test -x "$(swift_builddir)/dttools/release/$$app" || \
			{ echo "Missing Swift program $$app; run make before make install" >&2; exit 1; }; \
	done
	test -f "$(swift_builddir)/pam/release/libpam-swift.so" || \
		{ echo "Missing Swift PAM library; run make before make install" >&2; exit 1; }
	@for tool in $(swift_tooltalk_programs); do \
		test -x "$(swift_builddir)/tooltalk/release/$$tool" || \
			{ echo "Missing Swift ToolTalk program $$tool; run make before make install" >&2; exit 1; }; \
	done
	test -f "$(swift_builddir)/tooltalk/release/libtt-swift.so" || \
		{ echo "Missing Swift ToolTalk library; run make before make install" >&2; exit 1; }
	test -x "$(swift_builddir)/dtterm/release/dtterm" || \
		{ echo "Missing Swift terminal; run make before make install" >&2; exit 1; }
	$(MKDIR_P) "$(DESTDIR)$(bindir)"
	$(INSTALL_PROGRAM) "$(swift_builddir)/dtfile/release/dtfile" "$(DESTDIR)$(bindir)/dtfile"
	$(INSTALL_PROGRAM) "$(swift_builddir)/dtfile/release/dtfile_copy" "$(DESTDIR)$(bindir)/dtfile_copy"
	$(INSTALL_PROGRAM) "$(swift_builddir)/dtpad/release/dtpad" "$(DESTDIR)$(bindir)/dtpad"
	$(INSTALL_PROGRAM) "$(swift_builddir)/dtpanel/release/dtpanel" "$(DESTDIR)$(bindir)/dtpanel"
	$(INSTALL_PROGRAM) "$(swift_builddir)/dticon/release/dticon-swift" "$(DESTDIR)$(bindir)/dticon-swift"
	$(INSTALL_PROGRAM) "$(swift_builddir)/dticon/release/dticon-swift" "$(DESTDIR)$(bindir)/dticon"
	$(INSTALL_PROGRAM) "$(swift_builddir)/dtwm/release/dtwm-swift" "$(DESTDIR)$(bindir)/dtwm-swift"
	$(INSTALL_PROGRAM) "$(swift_builddir)/dtwm/release/dtwm-swift" "$(DESTDIR)$(bindir)/dtwm"
	$(INSTALL_PROGRAM) "$(swift_builddir)/dtwm/release/mwm-swift" "$(DESTDIR)$(bindir)/mwm-swift"
	$(INSTALL_PROGRAM) "$(swift_builddir)/dtwm/release/mwm-swift" "$(DESTDIR)$(bindir)/mwm"
	$(INSTALL_PROGRAM) "$(swift_builddir)/dtsession/release/dtsession-swift" "$(DESTDIR)$(bindir)/dtsession-swift"
	$(INSTALL_PROGRAM) "$(swift_builddir)/dtsession/release/dtsession-swift" "$(DESTDIR)$(bindir)/dtsession"
	@for app in $(swift_login_programs); do \
		echo " $(INSTALL_PROGRAM) $$app"; \
		$(INSTALL_PROGRAM) "$(swift_builddir)/dtlogin/release/$$app-swift" "$(DESTDIR)$(bindir)/$$app-swift" || exit 1; \
		$(INSTALL_PROGRAM) "$(swift_builddir)/dtlogin/release/$$app-swift" "$(DESTDIR)$(bindir)/$$app" || exit 1; \
	done
	@for tool in $(swift_tooltalk_programs); do \
		echo " $(INSTALL_PROGRAM) $$tool"; \
		$(INSTALL_PROGRAM) "$(swift_builddir)/tooltalk/release/$$tool" "$(DESTDIR)$(bindir)/$$tool" || exit 1; \
	done
	@for app in $(swift_tools_programs); do \
		echo " $(INSTALL_PROGRAM) $$app"; \
		$(INSTALL_PROGRAM) "$(swift_builddir)/dttools/release/$$app" "$(DESTDIR)$(bindir)/$$app" || exit 1; \
	done
	-chown root "$(DESTDIR)$(bindir)/dtappgather" && chmod 4755 "$(DESTDIR)$(bindir)/dtappgather"
	$(INSTALL_PROGRAM) "$(swift_builddir)/dtterm/release/dtterm" "$(DESTDIR)$(bindir)/dtterm"
	@for app in $(swift_desktop_programs); do \
		test -x "$(swift_builddir)/$$app/release/$$app" || \
			{ echo "Missing Swift program $$app; run make before make install" >&2; exit 1; }; \
		echo " $(INSTALL_PROGRAM) $$app"; \
		$(INSTALL_PROGRAM) "$(swift_builddir)/$$app/release/$$app" "$(DESTDIR)$(bindir)/$$app" || exit 1; \
	done
	@for tool in $(swift_desktop_tools); do \
		package=$${tool%%:*}; program=$${tool#*:}; \
		echo " $(INSTALL_PROGRAM) $$program"; \
		$(INSTALL_PROGRAM) "$(swift_builddir)/$$package/release/$$program" "$(DESTDIR)$(bindir)/$$program" || exit 1; \
	done
	$(MKDIR_P) "$(DESTDIR)$(libdir)" "$(DESTDIR)$(includedir)/pam-swift/security"
	$(INSTALL_PROGRAM) "$(swift_builddir)/pam/release/libpam-swift.so" "$(DESTDIR)$(libdir)/libpam-swift.so"
	$(INSTALL_PROGRAM) "$(swift_builddir)/tooltalk/release/libtt-swift.so" "$(DESTDIR)$(libdir)/libtt-swift.so"
	$(INSTALL_DATA) "$(swift_pam_srcdir)/Include/security/pam_appl.h" "$(DESTDIR)$(includedir)/pam-swift/security/pam_appl.h"
	$(INSTALL_DATA) "$(swift_pam_srcdir)/Include/security/pam_modules.h" "$(DESTDIR)$(includedir)/pam-swift/security/pam_modules.h"

uninstall-hook:
	for app in $(swift_desktop_programs); do rm -f "$(DESTDIR)$(bindir)/$$app"; done
	for tool in $(swift_desktop_tools); do rm -f "$(DESTDIR)$(bindir)/$${tool#*:}"; done
	rm -f "$(DESTDIR)$(bindir)/dtfile" "$(DESTDIR)$(bindir)/dtfile_copy" \
		"$(DESTDIR)$(bindir)/dtpad" "$(DESTDIR)$(bindir)/dtpanel" \
		"$(DESTDIR)$(bindir)/dtwm" "$(DESTDIR)$(bindir)/mwm" \
		"$(DESTDIR)$(bindir)/dtwm-swift" "$(DESTDIR)$(bindir)/mwm-swift" \
		"$(DESTDIR)$(bindir)/dtsession" "$(DESTDIR)$(bindir)/dtsession-swift" \
		"$(DESTDIR)$(bindir)/dticon" "$(DESTDIR)$(bindir)/dticon-swift" \
		"$(DESTDIR)$(bindir)/dtlogin" "$(DESTDIR)$(bindir)/dtlogin-swift" \
		"$(DESTDIR)$(bindir)/dtgreet" "$(DESTDIR)$(bindir)/dtgreet-swift" \
		"$(DESTDIR)$(bindir)/dtchooser" "$(DESTDIR)$(bindir)/dtchooser-swift" \
		"$(DESTDIR)$(bindir)/dtaction" "$(DESTDIR)$(bindir)/dtexec" \
		"$(DESTDIR)$(bindir)/dtdbcache" "$(DESTDIR)$(bindir)/dtdspmsg" \
		"$(DESTDIR)$(bindir)/dtsearchpath" "$(DESTDIR)$(bindir)/dtappgather" \
		"$(DESTDIR)$(bindir)/dttypes" \
		"$(DESTDIR)$(bindir)/ttsession-swift" \
		"$(DESTDIR)$(bindir)/rpc.ttdbserver-swift" \
		"$(DESTDIR)$(bindir)/tt_type_comp-swift" \
		"$(DESTDIR)$(bindir)/ttauth-swift" \
		"$(DESTDIR)$(bindir)/tttrace-swift" \
		"$(DESTDIR)$(bindir)/tttar-swift" \
		"$(DESTDIR)$(bindir)/ttdbck-swift" \
		"$(DESTDIR)$(bindir)/ttcp-swift" \
		"$(DESTDIR)$(bindir)/ttmv-swift" \
		"$(DESTDIR)$(bindir)/ttrm-swift" \
		"$(DESTDIR)$(bindir)/ttrmdir-swift" \
		"$(DESTDIR)$(libdir)/libtt-swift.so" \
		"$(DESTDIR)$(bindir)/dtterm" \
		"$(DESTDIR)$(libdir)/libpam-swift.so" \
		"$(DESTDIR)$(CDE_INSTALLATION_TOP)/config/dtsession-swift.resources" \
		"$(DESTDIR)$(includedir)/pam-swift/security/pam_appl.h" \
		"$(DESTDIR)$(includedir)/pam-swift/security/pam_modules.h"
	rmdir "$(DESTDIR)$(includedir)/pam-swift/security" "$(DESTDIR)$(includedir)/pam-swift" 2>/dev/null || :
	@set -e; iconroot="$(DESTDIR)$(CDE_DATA_TOP)/appconfig/icons/C"; \
	for icon in $(global_svg_icons); do \
		rel="$${icon#$(swift_icon_srcdir)/icons/}"; \
		rm -f "$$iconroot/$$rel"; \
	done

install-data-hook:
	-if [ $(CDE_INSTALLATION_TOP)/bin != $(bindir) ];then \
		cd $(DESTDIR)$(CDE_INSTALLATION_TOP) && $(LN_S) $(bindir) bin ; fi
	$(MKDIR_P) "$(DESTDIR)$(CDE_INSTALLATION_TOP)/config"
	$(INSTALL_DATA) "$(swift_session_config)" "$(DESTDIR)$(CDE_INSTALLATION_TOP)/config/dtsession-swift.resources"
	$(MKDIR_P) "$(DESTDIR)$(CDE_INSTALLATION_TOP)/wallpapers"
	@set -e; names="$(SWIFT_WALLPAPERS)"; \
	test "$$names" != all || names=`cd "$(swift_wallpaper_srcdir)" && ls`; \
	for name in $$names; do \
		test -f "$(swift_wallpaper_srcdir)/$$name" || continue; \
		$(INSTALL_DATA) "$(swift_wallpaper_srcdir)/$$name" "$(DESTDIR)$(CDE_INSTALLATION_TOP)/wallpapers/$$name"; \
	done
	@set -e; iconroot="$(DESTDIR)$(CDE_DATA_TOP)/appconfig/icons/C"; \
	for category in $(global_icon_categories); do \
		$(MKDIR_P) "$$iconroot/$$category"; \
		for icon in "$(swift_icon_srcdir)/icons/$$category"/*.svg; do \
			test -f "$$icon" || continue; \
			$(INSTALL_DATA) "$$icon" "$$iconroot/$$category/"; \
		done; \
	done
