#pragma once

/* Load native declarations before dropping RPC's small macro. */
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <windowsx.h>
#include <commctrl.h>
#include <oleacc.h>
#include <oleauto.h>
#include <shellapi.h>
#include <commdlg.h>
#include <shlobj.h>
#ifdef small
#undef small
#endif
