/*
 * CDE - Common Desktop Environment
 *
 * Copyright (c) 1993-2012, The Open Group. All rights reserved.
 *
 * These libraries and programs are free software; you can
 * redistribute them and/or modify them under the terms of the GNU
 * Lesser General Public License as published by the Free Software
 * Foundation; either version 2 of the License, or (at your option)
 * any later version.
 *
 * These libraries and programs are distributed in the hope that
 * they will be useful, but WITHOUT ANY WARRANTY; without even the
 * implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
 * PURPOSE. See the GNU Lesser General Public License for more
 * details.
 *
 * You should have received a copy of the GNU Lesser General Public
 * License along with these libraries and programs; if not, write
 * to the Free Software Foundation, Inc., 51 Franklin Street, Fifth
 * Floor, Boston, MA 02110-1301 USA
 */
/* $TOG: CmdMain.c /main/15 1998/04/20 12:46:37 mgreess $ */
/* 
 * (c) Copyright 1997, The Open Group 
 */
/***************************************************************************
*
* File:         CmdMain.c
* Description:  Command execution system
* Language:     C
*
** (c) Copyright 1993, 1994 Hewlett-Packard Company
** (c) Copyright 1993, 1994 International Business Machines Corp.
** (c) Copyright 1993, 1994 Sun Microsystems, Inc.
** (c) Copyright 1993, 1994 Novell, Inc.
***************************************************************************/

#include "CmdInvP.h"
#include <Dt/CmdInv.h>

#include <fcntl.h>
#include <termios.h>
#include <errno.h>
#include <unistd.h>
#include <sys/stat.h>
#ifdef _SUN_OS   /* to get the define for NOFILE */
#include <sys/param.h>
#endif /* _SUN_OS */
#define X_INCLUDE_PWD_H
#define XOS_USE_XT_LOCKING
#include <X11/Xos_r.h>

#include <Dt/CommandM.h>
#include <Dt/EnvControlP.h>
#include <Dt/DtNlUtils.h>
#include <Dt/Utility.h>

#include <Dt/ActionDb.h>
#include <Dt/ActionUtilP.h>
#include "myassertP.h"
#include "DtSvcLock.h"

#define MAX_EXEC_ARGS		1000    /* Maximum number of arguments for */
					/* execvp call. */

#define Cmd_FreeAllocatedStringVector(sv) \
		_DtCmdFreeStringVector(sv);\
		XtFree((char *)sv);

/*
 * Global variables for the Command Invoker.
 */
static char _cmdClientHost[MAXHOSTNAMELEN];

/*
 * Static function declarations:.
 */

static int DtCmdGetWindowType(
        unsigned long windowTypeMask);
static void _DtCmdInitializeErrorMessages(void);

/*
 * Command invocatin error messages.
 */
static char 	*errorExec,
		*errorFork,
     		*errorRequest,
		*errorChdir,
		*errorRemoteHost,
		*successHost;

/******************************************************************************
 *
 * _DtCmdCommandInvokerExecute - executes a request on the local host.
 *   A request for any other host fails.
 *
 * RETURNS:  int
 *
 *   _CMD_EXECUTE_SUCCESS	- successful execution
 *   _CMD_EXECUTE_FAILURE	- execution failed
 *   _CMD_EXECUTE_FATAL		- the request contains invalid information
 *
 *
 *****************************************************************************/

int
_DtCmdCommandInvokerExecute (
	char *errorMessage,		/* MODIFIED */
	DtSvcMsgContext replyContext,	/* OBSOLETE -- always NULL */
	int  winMask,
	char *contextHost,
	char *contextDir,
	char *contextFile,		/* OBSOLETE -- always NULL */
	char *execParms,
	char *execHost,
	char *execString,
        char *procId,
        char *tmpFiles,
	DtCmdInvExecuteProc success_proc,
	void *success_data,
	DtCmdInvExecuteProc failure_proc,
	void *failure_data)

{
   int i, index1;
   int windowType;
   pid_t commandPid;
   char tmpDir [MAXPATHLEN];
   char **commandArray;
   char *theCommand = NULL;
   Boolean terminalRequest = False;
   char *commandArray2[MAX_EXEC_ARGS];
   char *toolRequest = NULL;	/* backward compatibility kludge */


   myassert( !(contextFile && replyContext) );

   /*
    * Check for a valid window-type.
    * This check is probably redundant but it converts the mask bits into
    * small integer values used by the rest of the command invoker code.
    */
   if ((windowType=
	DtCmdGetWindowType(winMask))== -1) 
   {
      (void) sprintf (errorMessage, errorRequest, toolRequest, 
		      DtTERMINAL, DtPERM_TERMINAL, DtOUTPUT_ONLY, 
		      DtSHARED_OUTPUT, "" /* Obsolete shell window */,
                      DtNO_STDIO);
      return (_CMD_EXECUTE_FATAL);
   }

   /*
    * Only local execution is supported.
    */
   if (!_DtIsSameHost(execHost,NULL))
   {
      (void) snprintf (errorMessage, MAX_BUF_SIZE, errorRemoteHost, execHost);
      return (_CMD_EXECUTE_FAILURE);
   }

   /* 
    * Create the command to be exec'ed.
    */
   if (windowType == PERM_TERMINAL || windowType == TERMINAL) 
   {
      _DtCmdCreateTerminalCommand (&theCommand, windowType, execString, 
	 execParms, execHost, procId, tmpFiles);
      terminalRequest = True;
   }
   else 
   {
      /* 
       * NO-STDIO || START-SESSION request.
       */
      
      theCommand = XtMalloc( 
         + strlen (cmd_Resources.dtexecPath)
         + strlen(" -open ") + 4 /* waitTime len */
         + strlen(" -ttprocid ") + strlen(_DtActNULL_GUARD(procId))
         + strlen(_DtActNULL_GUARD(tmpFiles)) 
         + strlen (execString) 
         + 5 /* for 2 quotes,2 blanks,null */);

      sprintf(theCommand,"%s -open %d -ttprocid '%s' %s %s",
          cmd_Resources.dtexecPath,
          0 /* wait time zero for NO_STDIO */,
          _DtActNULL_GUARD(procId),
          _DtActNULL_GUARD(tmpFiles), 
          execString);

   }

   /*
    * If this is a terminalRequest and the Command Invoker subprocess
    * is not executable, return now.
    */
   if (terminalRequest && !cmd_Globals.subprocess_ok) 
   {
      if (!(_DtCmdCheckForExecutable (cmd_Resources.dtexecPath))) 
      {
	 (void) sprintf (errorMessage, cmd_Globals.error_subprocess,
			 cmd_Resources.dtexecPath);
	 XtFree ((char *) theCommand);
	 return (_CMD_EXECUTE_FAILURE);
      }
      else
	 cmd_Globals.subprocess_ok = True;
   }

   /*
    * If this is a terminalRequest and the terminal emulator
    * is not executable, return now.
    */
   if (terminalRequest && !cmd_Globals.terminal_ok) 
   {
      if (!(_DtCmdCheckForExecutable (cmd_Resources.localTerminal))) 
      {
	 (void) sprintf (errorMessage, cmd_Globals.error_terminal, 
			 cmd_Resources.localTerminal);
	 XtFree ((char *) theCommand);
	 return (_CMD_EXECUTE_FAILURE);
      }
      else
	 cmd_Globals.terminal_ok = True;
   }

   /* 
    * Break the command into something execvp can handle
    * and then free "theCommand" if this is a termianl-based request.
    */
   commandArray = (char **) XtMalloc (MAX_EXEC_ARGS * sizeof (char *));
   _DtCmdStringToArrayOfStrings (theCommand, commandArray);

   XtFree (theCommand);

   /* 
    * Must first check to see if the execvp will potentially fail.
    *
    * Since the terminal emulator is pre-appended onto the execution
    * string, don't want to check it (should have been done during
    * startup (in _DtInitializeCommandInvoker)) but must check the
    * execution string that was passed in as part of the message.
    */
  /* Break the command into something execvp can handle */
    _DtCmdStringToArrayOfStrings (execString, commandArray2);

   if (!_DtCmdCheckForExecutable (commandArray2[0])) 
   {
      (void) sprintf (errorMessage, errorExec, commandArray2[0]);
      Cmd_FreeAllocatedStringVector (commandArray);
      _DtCmdFreeStringVector (commandArray2);
      return (_CMD_EXECUTE_FAILURE);
   }
   _DtCmdFreeStringVector (commandArray2);

   /*
    * Save the current directory and then "chdir" to the directory
    * to do the execution.  If the chdir fails, return.
    */
   if(NULL == getcwd (tmpDir, MAXPATHLEN))
   {
      perror(strerror(errno));
      return (_CMD_EXECUTE_FAILURE);  
   }

   if (!_DtCmdValidDir (_cmdClientHost, contextDir, contextHost)) 
   {
      Cmd_FreeAllocatedStringVector (commandArray);
      (void) sprintf (errorMessage, errorChdir, contextDir, execHost);
      if(-1 == chdir (tmpDir)) {
         perror(strerror(errno));
      }
      return (_CMD_EXECUTE_FAILURE);
   }

   /*
    * Restore the original environment and remove any DT
    * specific environment variables that were added.
    */
   (void) _DtEnvControl (DT_ENV_RESTORE_PRE_DT);

   /* Fork and then execvp the execution string */
   for (index1 = 0; (index1 < 10) && 
	    ((commandPid = fork ()) < 0); index1++) 
   {
      /* Out of resources ? */
      if (errno != EAGAIN) 
	 break;
      /* If not out of resources, sleep and try again */
      (void) sleep ((unsigned long) 2);
   }

   if (commandPid < 0) 
   {
      Cmd_FreeAllocatedStringVector (commandArray);
      if(-1 == chdir (tmpDir)) {
	  perror(strerror(errno)); 
      }
      (void) sprintf(errorMessage, errorFork, execHost);
      (void) _DtEnvControl (DT_ENV_RESTORE_POST_DT);
      return (_CMD_EXECUTE_FAILURE);
   }

   if (commandPid == 0) 
   {

#if defined(CSRG_BASED)
      setsid() ;
#else
      (void) setpgrp ();
#endif
     
      if (!terminalRequest ) 
      {
	 int fd;

	 /*
	  * Close stdout and redirect it to /dev/null.  If this
	  * is not done and the request writes to stdout, the
	  * output will be queued in an "unlinked" file in
	  * /tmp until the client using this code terminates.
	  */
	 if ((fd = open ("/dev/null", O_RDWR)) > 0)
	    (void) dup2 (fd, fileno (stdout));
      }

      /* 
       * Mark file descriptiors >=3 as "Close on Exec".
       */
      {
	long	open_max;

	open_max = sysconf(_SC_OPEN_MAX);
	if (open_max == -1)
	{
#ifdef _SUN_OS
          open_max = NOFILE;
#else
#if defined(_AIX)
          open_max = FOPEN_MAX;
#else
          open_max = FD_SETSIZE;
#endif
#endif /* _SUN_OS */
	}

        for (i=3; i < open_max; i++)
	    (void) fcntl (i, F_SETFD, 1);
      }


      (void) execvp (commandArray[0], commandArray);
	 
      /* Should never get here, but if you do, must exit */

      /*
       * The following message will be written to the errorlog
       * file if the request is not a terminal requests or
       * to the terminal window if the request requires a
       * terminal.
       */
      (void) sprintf (errorMessage, errorExec, commandArray[0]);
      (void) printf ("%s\n", errorMessage);
      (void) _exit (1);
   }

   /*
    * Restore the pre-fork environment.
    */
   (void) chdir (tmpDir);
   (void) _DtEnvControl (DT_ENV_RESTORE_POST_DT);

   Cmd_FreeAllocatedStringVector (commandArray);

   return (_CMD_EXECUTE_SUCCESS);
}

/******************************************************************************
 * 
 * DtCmdGetWindowType - given a window-type mask, determine its'
 *   internal window type number.
 *
 * It should not be possible for this to be called with a bogus mask, 
 *
 * PARAMETERS:
 *
 *   unsigned long mask;	- The request window type mask
 *
 * RETURNS: The window type if one if found, otherwise "-1".
 *
 *****************************************************************************/

static int 
DtCmdGetWindowType(
        unsigned long windowTypeMask) 
{
	int winTypeNum = -1;

	/*
	 * Determine the winType number recognized by dtexec
	 * The expected wintype input here is the value of the
	 * wintype bits in the action mask.  Convert this to the
	 * simple integers expected by dtexec.
	 */

	switch ( windowTypeMask )
	{
	case _DtAct_NO_STDIO_BIT:
		winTypeNum = 0;
		break;
	case _DtAct_TERMINAL_BIT:
		winTypeNum = TERMINAL;
		break;
	case _DtAct_PERM_TERM_BIT:
		winTypeNum = PERM_TERMINAL;
		break;
	default:
		myassert(0);	/* should never get here */
		winTypeNum = PERM_TERMINAL;
		break;
	} 

	
	return winTypeNum;
}

/******************************************************************************
 *
 * _DtActionCommandInvoke
 * ----------------------
 *	This is the primary entry point into the command invoker portion
 *	of the Dt Services library.  Command Actions are routed to this
 *	entry point.  This function is used to invoke local commands.
 *
 *	If logging is turned on, the success or failure message is logged.
 ******************************************************************************/
void
_DtActionCommandInvoke(
	long wintype,
        char * cwdHost,
        char * cwdDir,
        char * execString,
        char * termOpts,
        char * execHost,
        char * procId,
        char * tmpFiles,
        void (*success_proc)(char *, void *),
        void *success_data,
        void (*failure_proc)(char *, void *),
        void *failure_data)
{
	int status;
	char errorMessage[MAX_BUF_SIZE * 2];

	status = _DtCmdCommandInvokerExecute (errorMessage, NULL, 
			       wintype, 
			       cwdHost, cwdDir, NULL,
			       termOpts, execHost, execString,
                               procId, tmpFiles,
			       success_proc, success_data,
			       failure_proc, failure_data);
	switch (status)
	{
	case _CMD_EXECUTE_SUCCESS :
		if (cmd_Resources.executionHostLogging && success_data != NULL)
		{
			CallbackData *data;
			data = (CallbackData *) success_data;
			(void) sprintf (errorMessage, successHost, 
				data->actionLabel, execHost);
			_DtCmdLogErrorMessage (errorMessage);
		}
		if (success_proc != NULL)
			(*success_proc) (NULL, success_data);
		break;
	default :
		 /*
		  * _CMD_EXECUTE_FAILURE or _CMD_EXECUTE_FATAL
		  */
		if (cmd_Resources.executionHostLogging)
			_DtCmdLogErrorMessage (errorMessage);
		if (failure_proc != NULL)
			(*failure_proc) (errorMessage, failure_data);
		break;
	}
}

/******************************************************************************
 *
 * _DtCommandInvokerExecute -
 *
 *   This function allows a client to use the DT "Command Invoker"
 *   Library for its' process execution.  This function is intended
 *   for processes which do not use the Action Library.
 *
 *   The "fork" and "execvp" system calls are used.  Only local execution
 *   is supported.
 *
 * RETURNS: Nothing directly.  However, if the command is successfully 
 *   executed, the "success_proc" function is executed; otherwise, 
 *   the "failure_proc" function is executed.
 *
 *****************************************************************************/

void
_DtCommandInvokerExecute(
	char *request_name,
	char *context_host,
	char *context_dir,
	char *context_file,
	char *exec_parameters,
	char *exec_host,
	char *exec_string,
	DtCmdInvExecuteProc success_proc,
	void *success_data,
	DtCmdInvExecuteProc failure_proc,
	void *failure_data)

{
   _DtSvcAppLock(cmd_Globals.app_context);

   _DtActionCommandInvoke(_DtAct_NO_STDIO_BIT,context_host,
		context_dir, exec_string, exec_parameters, exec_host,
                NULL, NULL,
		success_proc,success_data, failure_proc,failure_data);
   _DtSvcAppUnlock(cmd_Globals.app_context);
		
}

/******************************************************************************
 *
 * _DtInitializeCommandInvoker - initialize some global variables and
 *   and call the appropriate initialization routines.
 *
 * PARAMETERS:
 *
 *   Display *display;		- The X server connection.
 *
 *   char *toolClass;		- The client's tool class.
 *
 *   char *appClass;		- The client's application class.
 *
 *   DtSvcMessageProc reloadDBHandler; - The callback function for handling
 *					 a "RELOAD-TYPES-DB" request. (OBSOLETE)
 *
 *   XtAppContext appContext;	- The client's application context.
 *
 *****************************************************************************/

void 
_DtInitializeCommandInvoker(
	Display *display,
	char *toolClass,	/* ignored */
	char *appClass,		/* ignored */
	DtSvcMessageProc reloadDBHandler,	/* OBSOLETE -- ignored */
	XtAppContext appContext)
{
   static	int beenCalled = 0;

   _DtSvcAppLock(appContext);

   /*
    * Prevent repeat calls
    */
   _DtSvcProcessLock();
   if ( beenCalled ) {
        _DtSvcProcessUnlock();
	return;
      }

   beenCalled++;

   cmd_Globals.app_context = appContext;

   _DtCmdBuildPathList ();

   _DtCmdInitializeErrorMessages ();

   /*
    * Must get the name of the invoking host, so that requests
    * for other hosts can be rejected.
    */
   if ((DtGetShortHostname(_cmdClientHost, MAXHOSTNAMELEN)) == -1) {
      _DtCmdLogErrorMessage ("Cannot determine the local host name.\n");
   }

   _DtCmdGetResources (display);

   _DtSvcProcessUnlock();
   _DtSvcAppUnlock(appContext);
}

/*****************************************************************************
 *
 * _DtCmdInitializeErrorMessages - initializes all of the command invoker's
 *   error messages.
 *
 * PARAMETERS: None.
 *
 * MODIFIED:  all of the Command Invoker's error messages are initialized.
 *
 *****************************************************************************/

static void 
_DtCmdInitializeErrorMessages( void )
{

   /* 
    * Non-Fatal -> Abort the request
    */
   errorChdir = strdup (((char *)Dt11GETMESSAGE(3, 2, "An attempt to change to the following directory:\n\n  %s\n\nfrom host \"%s\" failed.\n\nCheck the spelling and permissions and make sure the directory exists.")));

   errorExec = strdup (((char *)Dt11GETMESSAGE(3, 6, "An attempt to execute the following command failed:\n\n  %s\n\nCheck that the program exists, has the correct\npermissions and is executable.")));

   cmd_Globals.error_terminal = strdup (((char *)Dt11GETMESSAGE(3, 7, "This action cannot be started because the following\nterminal emulator cannot be executed:\n\n  %s\n\nCheck that the program exists, has the correct permissions\nand is executable.  This problem may have occurred because the\nprogram is not in your \"PATH\".")));

   errorFork = strdup (((char *)Dt11GETMESSAGE(3, 11, "An attempt to start a new process on host \"%s\" failed.\n\nTo continue, you may need to stop an unneeded process on this host.")));

   errorRequest = strdup (((char *)Dt11GETMESSAGE(3, 17, "This action's WINDOW_TYPE \"%s\" is un-recognized.\n\nThe WINDOW_TYPE should be one of the following:\n\n  %s, %s, %s,\n   %s, %s, or %s\n")));

   cmd_Globals.error_subprocess = strdup (((char *)Dt11GETMESSAGE(3, 18, "This action cannot be started because the DT subprocess program:\n\n   %s\n\ncannot be executed.  Check that the program has the correct\npermissions and is executable.")));

   errorRemoteHost = strdup (((char *)Dt11GETMESSAGE(3, 33, "This action cannot be executed on host \"%.256s\".\n\nExecuting actions on a remote host is not supported.")));

   /* 
    * Do not post a dialog, write to the error log file only.
    */

   successHost = strdup (((char *)Dt11GETMESSAGE(3, 21, "The action \"%s\" was successfully executed on host \"%s\".")));

   cmd_Globals.error_directory_name_map = strdup (((char *)Dt11GETMESSAGE(3, 22, "The directory \"%s\" on host \"%s\"\ncould not be converted to a network path.\n(%s)")));

}
