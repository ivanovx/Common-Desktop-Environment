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
/*
 * What is left of the BMS (Broadcast Message Server) support code: the
 * globals and the two helpers that the rest of CDE still uses.
 */

#include <errno.h>
#include <unistd.h>

#include <bms/sbport.h>
#include <bms/bms.h>
#include <Dt/Connect.h>

char *XeToolClass = NULL;
XeString XeProgName = (XeString) "<unknown program name>";

int
Xegetshorthostname(XeString buffer, unsigned int bufsize)
{
   XeString ptr;
   int status;

   if ((status = gethostname(buffer, bufsize)))
      return status;
   if ((ptr = strchr(buffer, '.')))
      *ptr = '\0';
   return 0;
}

#define SEP(p)    ((p)[0] == '\0' || (p)[0] == '/')
#define DOT(p)    ((p)[0] == '.' && SEP((p) + 1))
#define DOTDOT(p) ((p)[0] == '.' && DOT((p) + 1))

/*
 * '/' and '.' never occur inside a multibyte character in the supported
 * code sets, so the path can be handled byte by byte.
 */
XeString
XeEliminateDots(XeString path)
{
   char *components[MAXPATHLEN / 2 + 1];
   char **comp = components;
   char *src = path, *dst = path, *end = path;
   size_t length = path ? strlen(path) : 0;
   char ch;

   if (length == 0 || length > MAXPATHLEN) {
      errno = EINVAL;
      return NULL;
   }

   do {
      *comp = dst;

      /* copy the component and the separator that follows it */
      do {
	 ch = *src;
	 end = dst;
	 *dst++ = ch;
	 if (ch == '\0')
	    break;
	 src++;
      } while (ch != '/');

      while (*src == '/')
	 src++;

      if (*src == '\0' && end > path)
	 *end = ch = '\0';

      if (DOT(*comp)) {
	 dst = *comp;
	 if (dst > path) {
	    end = dst - 1;
	    *dst = '\0';
	 }
	 continue;
      }

      if (DOTDOT(*comp) && *comp > path) {
	 comp--;
	 if (!DOTDOT(*comp)) {
	    dst = *comp;
	    if (dst > path) {
	       end = dst - 1;
	       *dst = '\0';
	    } else {
	       if (path[0] == '/') {
		  /* /.. is the same as / */
		  dst = path + 1;
		  *dst = '\0';
		  comp++;
	       } else
		  path[0] = '.';
	       end = path + 1;
	       *end = '\0';
	    }
	    continue;
	 }
      }

      comp++;
   } while (ch != '\0');

   if (end > path)
      *end = '\0';

   return path;
}
