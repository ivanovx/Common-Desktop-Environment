MAINTAINERCLEANFILES = Makefile.in

bin_PROGRAMS = dtmail

dtmail_CXXFLAGS = -I../include -I../include/MotifApp -I../include/utils \
		  -I../include/DtMail -I../libDtMail/RFC -I$(x_includes) \
		  -I$(srcdir)/lib -I../../dthelp -DRELEASE_NOTES \
		  -DDTMAIL_TOOLTALK -DDTEDITOR

dtmail_LDADD = ../libDtMail/libDtMail.a ../MotifApp/libMotifApp.a \
		$(DTCLIENTLIBS) $(XTOOLLIB) $(TIRPCLIB)

dtmail_SOURCES = AliasListUiItem.C               AlternatesListUiItem.C \
		 AntiCheckBoxUiItem.C            AttachArea.C \
		 Attachment.C			 CheckBoxUiItem.C \
		 CheckForMailUiItem.C		 ComposeCmds.C \
		 CustomListUiItem.C		 Dialog.C \
		 DialogShell.C			 DmxMailbox.C \
		 DmxMessage.C			 DmxPrintJob.C \
		 DmxPrintOptions.C		 DmxPrintOutput.C \
                 DmxPrintSetup.C		 DmxUtils.C \
		 DtEditor.C			 DtMailEditor.C \
		 DtMailGenDialog.C		 DtMailWDM.C \
		 Editor.C			 EncryptedTextFieldUiItem.C \
		 FindDialog.C			 Fonts.C \
		 Icon.C				 IgnoreListUiItem.C \
		 InboxTextFieldUiItem.C		 \
		 IndexedOptionMenu.C		 IndexedOptionMenuUiItem.C \
		 ListUiItem.C			 MailRcSource.C \
		 MailRetrievalOptions.C		 MailSession.C \
		 MoveMenuListUiItem.C            MsgHndArray.C \
		 MsgScrollingList.C              NoOpCmd.C \
		 OptCmd.C                        PasswordDialogManager.C \
		 PropUi.C                        \
		 RoamApp.C                       RoamCmds.C \
		 RoamInterruptibleCmd.C          RoamMenuWindow.C \
		 ScaleUiItem.C                   SendMsgDialog.C \
		 Sort.C                          SortCmd.C \
		 SpinBoxUiItem.C                 StringTab.c \
		 TemplateListUiItem.C            TextFieldUiItem.C \
		 Undelete.C                      ViewMsgDialog.C \
		 WMSaveSession.C                 XmStrCollector.C \
		 XmTextEditor.C                  XtArgCollector.C \
		 dtb_utils.C                     options_stubs.C \
		 options_ui.C                    options_util.C

install-exec-hook:
if INSTALL_DTMAIL_SETGID
if REQUIRE_DTMAIL_SETGID
	chgrp mail "$(DESTDIR)$(bindir)/dtmail"
	chmod 2755 "$(DESTDIR)$(bindir)/dtmail"
else
# The mail group may not exist on every system.
	-chgrp mail "$(DESTDIR)$(bindir)/dtmail" && chmod 2755 "$(DESTDIR)$(bindir)/dtmail"
endif
else
	chmod 0755 "$(DESTDIR)$(bindir)/dtmail"
endif
