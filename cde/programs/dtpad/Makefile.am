MAINTAINERCLEANFILES = Makefile.in

applicationsdir = $(datadir)/applications
dist_applications_DATA = dtpad.desktop

EXTRA_PROGRAMS = dtpad

dtpad_CFLAGS = -DDT_LITE -DWORDWRAP

dtpad_LDADD = $(DTCLIENTLIBS) $(TIRPCLIB) $(XTOOLLIB)

if SOLARIS
dtpad_LDFLAGS = -lintl -lresolv
endif

dtpad_SOURCES = dtpad.c         editCB.c        fileCB.c \
		fileDlg.c       fileIo.c        formatCB.c \
		helpCB.c        helpDlg.c       main.c \
		optionsCB.c     printJob.c      printOutput.c \
		printSetup.c    session.c       ttMsgSupport.c \
		ttSaveSupport.c
