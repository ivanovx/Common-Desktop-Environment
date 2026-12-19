MAINTAINERCLEANFILES = Makefile.in

# ToolTalk is now the Swift package libs/tt-swift at the top of the repository.
# It is built here, before programs/, because the C programs link with its
# library and programs/tttypes runs its type compiler. programs/Makefile.am
# installs the result.
tooltalk_srcdir = $(abs_top_srcdir)/../libs/tt-swift
tooltalk_builddir = $(abs_top_builddir)/swift-build/tooltalk
tooltalk_sources = $(wildcard $(tooltalk_srcdir)/Package.swift \
	$(tooltalk_srcdir)/Sources/*/*.swift $(tooltalk_srcdir)/Sources/*/*.c \
	$(tooltalk_srcdir)/Sources/*/include/*)

if LINUX
swift_link_flags = -Xswiftc -static-stdlib
endif

all-local: $(tooltalk_builddir)/.built

$(tooltalk_builddir)/.built: $(tooltalk_sources)
	$(SWIFT) build -c release $(swift_link_flags) --package-path "$(tooltalk_srcdir)" --scratch-path "$(tooltalk_builddir)"
	touch "$@"
