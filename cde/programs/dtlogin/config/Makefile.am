
AM_CPPFLAGS = -DCDE_CONFIGURATION_TOP=$(CDE_CONFIGURATION_TOP) \
            -DCDE_INSTALLATION_TOP=$(CDE_INSTALLATION_TOP) \
            -DCDE_DATA_TOP=$(CDE_DATA_TOP) \
            -DCDE_LOGFILES_TOP=$(CDE_LOGFILES_TOP) \
            -DFONTALIASESCONFDIR=$(sysconfdir)/$(PACKAGE_TARNAME)/fontaliases \
            -DFONTALIASESDATADIR=$(pkgdatadir)/fontaliases \
	    -DKORNSHELL=$(KSH)

CPP_TARGETS = 0060.dtsysenv Dtlogin Xaccess Xconfig Xconfig.con	\
	Xconfig.nc Xfailsafe Xreset Xresources Xresources.ive	\
	Xservers Xservers.con Xservers.nc Xsession Xsession.ive	\
	Xsetup Xstartup current.session display.current.session	\
	display.home.session dtlslocale dtprofile home.session	\
	sys.dtprofile



if HAS_PAM_LIBRARY
CPP_TARGETS += dtlogin
dist_pam_DATA = dtlogin
pamdir = $(PAM_CONFDIR)
if NETBSD
PAM_AUTHENTICATION_MODULE = /usr/pkg/lib/security/pam_pwauth_suid.so
AM_CPPFLAGS += -DPAM_AUTHENTICATION_MODULE=$(PAM_AUTHENTICATION_MODULE)
endif
endif

if LINUX
AM_CPPFLAGS += -DXPROJECTROOT="/usr" -Dlinux -D__linux__
endif

if FREEBSD
AM_CPPFLAGS += -DFREEBSD -DXPROJECTROOT="/usr/local" -D__FreeBSD__
endif

if SOLARIS
AM_CPPFLAGS += -DXPROJECTROOT="/usr" -Dsun
endif

if OPENBSD
AM_CPPFLAGS += -DXPROJECTROOT="/usr/X11R6" -D__OpenBSD__
endif

if NETBSD
AM_CPPFLAGS += -DXPROJECTROOT="/usr/X11R7" -D__NetBSD__
endif

if BSD
AM_CPPFLAGS += -DCSRG_BASED
endif

# Pass XBINDIR on the make command line to select an installed X11 tree.
XBINDIR =
SESSREG = $(if $(XBINDIR),X11_BIN_DIR()/sessreg,@SESSREG@)
AM_CPPFLAGS += '-DSESSREG=$(SESSREG)'

if SET_UTMP_FILE
AM_CPPFLAGS += -DUTMP_FLAG="-u\ $(UTMP_FILE)"
endif

if SET_WTMP_FILE
AM_CPPFLAGS += -DWTMP_FLAG="-w\ $(WTMP_FILE)"
endif

BUILT_SOURCES = $(CPP_TARGETS)
CLEANFILES = $(CPP_TARGETS)

# Some of these are installed here, others are installed via
# programs/localization/

configsdir=$(CDE_DATA_TOP)/config
dist_configs_DATA = Xaccess Xconfig Xservers
dist_configs_SCRIPTS = sys.dtprofile Xfailsafe Xreset Xsetup Xstartup

xsessdir=$(CDE_DATA_TOP)/config/Xsession.d
dist_xsess_SCRIPTS = 0060.dtsysenv

dist_bin_SCRIPTS = Xsession

# fake - installed under a different name
sys.dtprofile: dtprofile
	$(RM) $@
	$(LN_S) $< $@

# regular targets
# Expand X11_BIN_DIR after cpp so it cannot expand platform names inside
# the selected path. An empty template argument leaves a bare command
# (such as xterm) when no directory override was supplied.
x11_replacement = $(subst |,\|,$(subst &,\&,$(XBINDIR)))

Xservers.nc_flags = -DNO_CONSOLE
Xsession.ive_flags = -DIVE

Xservers Xservers.con Xservers.nc: Xservers.src
Xsession Xsession.ive: Xsession.src _common.ksh.src
Xsetup: Xsetup.src _common.ksh.src
Xfailsafe: Xfailsafe.src
Xreset: Xreset.src
Xstartup: Xstartup.src

Xservers Xservers.con Xservers.nc Xsession Xsession.ive Xsetup Xfailsafe Xreset Xstartup: Makefile
	$(GENCPP) -P -DXCOMM=# $(AM_CPPFLAGS) $($@_flags) $(srcdir)/$(basename $@).src > $@.tmp
	sed -e 's|X11_BIN_DIR()/|$(x11_replacement:%=%/)|g' \
	    -e 's|X11_BIN_DIR(\([^)]*\))|$(or $(x11_replacement),\1)|g' $@.tmp > $@.out
	mv -f $@.out $@
	$(RM) $@.tmp

0060.dtsysenv: 0060.dtsysenv.src
	$(RM) $@
	$(GENCPP) -P -DXCOMM=# $(AM_CPPFLAGS)  $< > $@

Dtlogin: Dtlogin.src
	$(RM) $@
	$(GENCPP) -P -DXCOMM=# $(AM_CPPFLAGS) $< > $@

Xaccess: Xaccess.src
	$(RM) $@
	$(GENCPP) -P -DXCOMM=# $(AM_CPPFLAGS) $< > $@

Xconfig: Xconfig.src
	$(RM) $@
	$(GENCPP) -P -DXCOMM=# $(AM_CPPFLAGS) $< > $@

Xconfig.con: Xconfig.src
	$(RM) $@
	$(GENCPP) -P -DXCOMM=# $(AM_CPPFLAGS) $< > $@

Xconfig.nc: Xconfig.src
	$(RM) $@
	$(GENCPP) -P -DXCOMM=# $(AM_CPPFLAGS) -DNO_CONSOLE $< > $@

Xresources: Xresources.src
	$(RM) $@
	$(GENCPP) -P -DXCOMM=# $(AM_CPPFLAGS) $< > $@

Xresources.ive: Xresources.src
	$(RM) $@
	$(GENCPP) -P -DXCOMM=# $(AM_CPPFLAGS) -DIVE $< > $@

current.session: current.session.src
	$(RM) $@
	$(GENCPP) -P -DXCOMM=# $(AM_CPPFLAGS) $< > $@

display.current.session: display.current.session.src
	$(RM) $@
	$(GENCPP) -P -DXCOMM=# $(AM_CPPFLAGS) $< > $@

display.home.session: display.home.session.src
	$(RM) $@
	$(GENCPP) -P -DXCOMM=# $(AM_CPPFLAGS) $< > $@

dtlslocale: dtlslocale.src
	$(RM) $@
	$(GENCPP) -P -DXCOMM=# $(AM_CPPFLAGS) $< > $@

dtprofile: dtprofile.src
	$(RM) $@
	$(GENCPP) -P -DXCOMM=# $(AM_CPPFLAGS) $< > $@

home.session: home.session.src
	$(RM) $@
	$(GENCPP) -P -DXCOMM=# $(AM_CPPFLAGS) $< > $@

dtlogin: dtlogin.src
	$(RM) $@
	$(GENCPP) -P -DXCOMM=# $(AM_CPPFLAGS) $< > $@
