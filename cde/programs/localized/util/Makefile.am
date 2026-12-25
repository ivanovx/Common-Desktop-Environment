MAINTAINERCLEANFILES = Makefile.in

# merge puts the messages of the .tmsg files into app-defaults, types and
# palettes. It is dtmerge of programs/dtbuild-swift now; the C merge and
# mkcatdefs, which needed libDtSvc, are gone.
dtbuild_srcdir = $(abs_top_srcdir)/../programs/dtbuild-swift
dtbuild_builddir = $(abs_top_builddir)/swift-build/dtbuild
dtbuild_sources = $(wildcard $(dtbuild_srcdir)/Package.swift $(dtbuild_srcdir)/Sources/*/*.swift)

CLEANFILES = merge

all-local: merge

merge: $(dtbuild_sources)
	$(SWIFT) build -c release --product dtmerge --package-path "$(dtbuild_srcdir)" --scratch-path "$(dtbuild_builddir)"
	$(LN_S) -f "$(dtbuild_builddir)/release/dtmerge" $@
