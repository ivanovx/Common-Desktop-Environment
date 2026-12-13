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
/* $XConsortium: cmxdr.h /main/1 1996/04/21 19:22:17 drk $ */
/*
 *  (c) Copyright 1993, 1994 Hewlett-Packard Company
 *  (c) Copyright 1993, 1994 International Business Machines Corp.
 *  (c) Copyright 1993, 1994 Novell, Inc.
 *  (c) Copyright 1993, 1994 Sun Microsystems, Inc.
 */

#ifndef _CMXDR_H
#define _CMXDR_H

#include <stdint.h>
#include <EUSCompat.h>
#include "ansi_c.h"
#include "csa.h"

/*
 * xdr routines for xapia csa data structures
 */

/*
 * XDR longs are signed 32-bit values.  Some RPC implementations
 * zero-extend them into a 64-bit long, so use a signed int for the
 * wire value and check the range before narrowing on encode.
 */
static inline bool_t
xdr_time_long(XDR *xdrs, long *objp)
{
	int seconds = 0;

	if (xdrs->x_op == XDR_ENCODE) {
		if (*objp < INT32_MIN || *objp > INT32_MAX)
			return (FALSE);
		seconds = (int)*objp;
	}
	if (!xdr_int(xdrs, &seconds))
		return (FALSE);
	if (xdrs->x_op == XDR_DECODE)
		*objp = seconds;
	return (TRUE);
}

bool_t xdr_CSA_extension(XDR *xdrs, CSA_extension *objp);

bool_t xdr_CSA_date_time_entry(XDR *xdrs, CSA_date_time_entry *objp);

bool_t xdr_CSA_date_time_list(XDR *xdrs, CSA_date_time_list *objp);

bool_t xdr_CSA_calendar_user(XDR *xdrs, CSA_calendar_user *objp);

bool_t xdr_CSA_access_rights(XDR *xdrs, CSA_access_rights *objp);

bool_t xdr_CSA_access_list(XDR *xdrs, CSA_access_list *objp);

bool_t xdr_CSA_attendee(XDR *xdrs, CSA_attendee *objp);

bool_t xdr_CSA_attendee_list(XDR *xdrs, CSA_attendee_list *objp);

bool_t xdr_CSA_opaque_data(XDR *xdrs, CSA_opaque_data *objp);

bool_t xdr_CSA_reminder(XDR *xdrs, CSA_reminder *objp);

bool_t xdr_CSA_attribute_value(XDR *xdrs, CSA_attribute_value *objp);

#endif

