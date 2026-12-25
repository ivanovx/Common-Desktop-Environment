MAINTAINERCLEANFILES = Makefile.in

# dtcpp turns the .src templates (types, session files, dtopen,
# dtprintegrate) into data: the configure GENCPP. It is the Swift port of
# NetBSD tradcpp from programs/dtbuild-swift, with the same output.
dtbuild_srcdir = $(abs_top_srcdir)/../programs/dtbuild-swift
dtbuild_builddir = $(abs_top_builddir)/swift-build/dtbuild
dtbuild_sources = $(wildcard $(dtbuild_srcdir)/Package.swift $(dtbuild_srcdir)/Sources/*/*.swift)

CLEANFILES = dtcpp

all-local: dtcpp

dtcpp: $(dtbuild_sources)
	$(SWIFT) build -c release --product dtcpp --package-path "$(dtbuild_srcdir)" --scratch-path "$(dtbuild_builddir)"
	$(LN_S) -f "$(dtbuild_builddir)/release/dtcpp" $@
