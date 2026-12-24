MAINTAINERCLEANFILES = Makefile.in

# Files of the programs that are now written in Swift: the login scripts, the
# PAM services, the session settings, the resources, the message sources, the
# terminal description and the menu entries. The sources are in utils/ at the
# top of the repository; this directory only generates and installs them.
# programs/localized merges some of them with the translations.
utils = $(abs_top_srcdir)/../utils

DTSM_CMD1 = $(CDE_INSTALLATION_TOP)/bin/dtaction OpenHomeDir
DTSM_CMD2 = $(CDE_INSTALLATION_TOP)/bin/dtfile -dir ~ -geometry +700+0
DTSM_CMD4 = $(CDE_INSTALLATION_TOP)/bin/dthelpview -helpVolume Intromgr
DTSM_CMD5 = $(CDE_INSTALLATION_TOP)/bin/dtaction Dthelpgen_delay

UTILS_DEFINES = -DCDE_CONFIGURATION_TOP=$(CDE_CONFIGURATION_TOP) \
	-DCDE_INSTALLATION_TOP=$(CDE_INSTALLATION_TOP) \
	-DCDE_DATA_TOP=$(CDE_DATA_TOP) \
	-DCDE_LOGFILES_TOP=$(CDE_LOGFILES_TOP) \
	-DFONTALIASESCONFDIR=$(sysconfdir)/$(PACKAGE_TARNAME)/fontaliases \
	-DFONTALIASESDATADIR=$(pkgdatadir)/fontaliases \
	-DKORNSHELL=$(KSH) -DXRDB=$(XRDB) -DSESSREG=$(SESSREG) \
	-DDTSM_CMD1="\"$(DTSM_CMD1)\"" \
	-DDTSM_CMD2="\"$(DTSM_CMD2)\"" \
	-DDTSM_CMD4="\"$(DTSM_CMD4)\"" \
	-DDTSM_CMD5="\"$(DTSM_CMD5)\""

if LINUX
UTILS_DEFINES += -DXPROJECTROOT="/usr" -Dlinux -D__linux__
endif

if FREEBSD
UTILS_DEFINES += -DFREEBSD -DXPROJECTROOT="/usr/local" -D__FreeBSD__
endif

if SOLARIS
UTILS_DEFINES += -DXPROJECTROOT="/usr" -Dsun
endif

if OPENBSD
UTILS_DEFINES += -DXPROJECTROOT="/usr/X11R6" -D__OpenBSD__
endif

if NETBSD
UTILS_DEFINES += -DXPROJECTROOT="/usr/X11R7" -D__NetBSD__
endif

if BSD
UTILS_DEFINES += -DCSRG_BASED
endif

if SET_UTMP_FILE
UTILS_DEFINES += -DUTMP_FLAG="-u\ $(UTMP_FILE)"
endif

if SET_WTMP_FILE
UTILS_DEFINES += -DWTMP_FLAG="-w\ $(WTMP_FILE)"
endif

LOGIN_FILES = 0060.dtsysenv Dtlogin Xaccess Xconfig Xfailsafe Xreset \
	Xresources Xservers Xsession Xsetup Xstartup current.session \
	display.current.session display.home.session home.session \
	dtlslocale dtprofile
SESSION_FILES = Dtsession dtloadresources dtsession.msg sys.font \
	sys.resources sys.session
BUILT_SOURCES = $(LOGIN_FILES) $(SESSION_FILES) sys.dtprofile dtsession_res \
	dtfile.config Dtterm.ad Dtwm.defs sys.dtwmrc 0010.dtpaths 0030.dttmpdir \
	Dthello Dtscreen Dtstyle Palettes
CLEANFILES = $(BUILT_SOURCES)

# Some of these are installed here, others by programs/localized.
configsdir = $(CDE_INSTALLATION_TOP)/config
configs_DATA = Xaccess Xconfig Xservers $(utils)/dtterm/dtterm.ti
configs_SCRIPTS = sys.dtprofile Xfailsafe Xreset Xsetup Xstartup

xsessdir = $(CDE_INSTALLATION_TOP)/config/Xsession.d
xsess_SCRIPTS = 0010.dtpaths 0030.dttmpdir 0060.dtsysenv

bin_SCRIPTS = Xsession dtsession_res

applicationsdir = $(datadir)/applications
applications_DATA = $(utils)/dtfile/dtfile.desktop \
	$(utils)/dtpad/dtpad.desktop $(utils)/dtterm/dtterm.desktop

# In a directory of their own: on a file system that ignores case, "dtlogin"
# and "Dtlogin" are the same file.
if HAS_PAM_LIBRARY
PAM_FILES = pam/dtlogin pam/dtsession
BUILT_SOURCES += $(PAM_FILES)
pamdir = $(PAM_CONFDIR)
pam_DATA = $(PAM_FILES)
if FREEBSD
PAM_DEFINES = -DPAM_AUTHENTICATION_MODULE=/usr/local/lib/security/pam_pwauth_suid.so
endif
if NETBSD
PAM_DEFINES = -DPAM_AUTHENTICATION_MODULE=/usr/pkg/lib/security/pam_pwauth_suid.so
endif
endif

GENERATE = $(GENCPP) -P $(UTILS_DEFINES)

0060.dtsysenv: $(utils)/dtlogin/0060.dtsysenv.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtlogin/0060.dtsysenv.src > $@

Dtlogin: $(utils)/dtlogin/Dtlogin.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtlogin/Dtlogin.src > $@

Xaccess: $(utils)/dtlogin/Xaccess.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtlogin/Xaccess.src > $@

Xconfig: $(utils)/dtlogin/Xconfig.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtlogin/Xconfig.src > $@

Xfailsafe: $(utils)/dtlogin/Xfailsafe.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtlogin/Xfailsafe.src > $@

Xreset: $(utils)/dtlogin/Xreset.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtlogin/Xreset.src > $@

Xresources: $(utils)/dtlogin/Xresources.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtlogin/Xresources.src > $@

Xservers: $(utils)/dtlogin/Xservers.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtlogin/Xservers.src > $@

Xsession: $(utils)/dtlogin/Xsession.src $(utils)/dtlogin/_common.ksh.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtlogin/Xsession.src > $@

Xsetup: $(utils)/dtlogin/Xsetup.src $(utils)/dtlogin/_common.ksh.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtlogin/Xsetup.src > $@

Xstartup: $(utils)/dtlogin/Xstartup.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtlogin/Xstartup.src > $@

current.session: $(utils)/dtlogin/current.session.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtlogin/current.session.src > $@

display.current.session: $(utils)/dtlogin/display.current.session.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtlogin/display.current.session.src > $@

display.home.session: $(utils)/dtlogin/display.home.session.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtlogin/display.home.session.src > $@

home.session: $(utils)/dtlogin/home.session.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtlogin/home.session.src > $@

dtlslocale: $(utils)/dtlogin/dtlslocale.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtlogin/dtlslocale.src > $@

dtprofile: $(utils)/dtlogin/dtprofile.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtlogin/dtprofile.src > $@

# installed under this name
sys.dtprofile: dtprofile
	$(RM) $@
	$(LN_S) dtprofile $@

Dtsession: $(utils)/dtsession/Dtsession.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtsession/Dtsession.src > $@

dtloadresources: $(utils)/dtsession/dtloadresources.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtsession/dtloadresources.src > $@
	chmod 755 $@

dtsession.msg: $(utils)/dtsession/dtsession.msg.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtsession/dtsession.msg.src > $@

sys.font: $(utils)/dtsession/sys.font.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtsession/sys.font.src > $@

sys.resources: $(utils)/dtsession/sys.resources.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtsession/sys.resources.src > $@

sys.session: $(utils)/dtsession/sys.session.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtsession/sys.session.src > $@

dtsession_res: dtloadresources
	$(RM) $@
	$(LN_S) dtloadresources $@

dtfile.config: $(utils)/dtfile/dtfile.config.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtfile/dtfile.config.src > $@

Dtterm.ad: $(utils)/dtterm/Dtterm.ad.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtterm/Dtterm.ad.src > $@

Dtwm.defs: $(utils)/dtwm/Dtwm.defs.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtwm/Dtwm.defs.src > $@

sys.dtwmrc: $(utils)/dtwm/sys.dtwmrc.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtwm/sys.dtwmrc.src > $@

# app-defaults and palette names for programs/localized
Dthello: $(utils)/dthello/Dthello.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dthello/Dthello.src > $@

Dtscreen: $(utils)/dtscreen/Dtscreen.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtscreen/Dtscreen.src > $@

Dtstyle: $(utils)/dtstyle/Dtstyle.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtstyle/Dtstyle.src > $@

Palettes: $(utils)/dtstyle/Palettes.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtstyle/Palettes.src > $@

0010.dtpaths: $(utils)/dtsearchpath/0010.dtpaths.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtsearchpath/0010.dtpaths.src > $@

0030.dttmpdir: $(utils)/dtsearchpath/0030.dttmpdir.src
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(utils)/dtsearchpath/0030.dttmpdir.src > $@

# The PAM service builds on the shared stack of the distribution, if it has one.
pam/dtlogin: $(utils)/pam/dtlogin.src
	$(MKDIR_P) pam
	$(RM) $@
	stack=; \
	if test -f $(PAM_CONFDIR)/common-auth; then stack=-DPAM_STACK_DEBIAN; \
	elif test -f $(PAM_CONFDIR)/system-auth; then stack=-DPAM_STACK_REDHAT; fi; \
	$(GENERATE) -DXCOMM=# $$stack $(PAM_DEFINES) $(utils)/pam/dtlogin.src > $@

pam/dtsession: $(utils)/pam/dtsession.src
	$(MKDIR_P) pam
	$(RM) $@
	$(GENERATE) -DXCOMM=# $(PAM_DEFINES) $(utils)/pam/dtsession.src > $@

install-data-hook:
	@TIC@ $(utils)/dtterm/dtterm.ti
