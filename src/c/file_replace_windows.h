#pragma once

#include <windows.h>

typedef BOOL (WINAPI *vmd_replace_file_fn)(LPCWSTR, LPCWSTR, LPCWSTR, DWORD, LPVOID, LPVOID);

static inline DWORD vmd_replace_file_windows(LPCWSTR path, LPCWSTR temporary, LPCWSTR backup) {
    /* Some TinyCC import libraries omit this Kernel32 export. */
    HMODULE kernel = GetModuleHandleW(L"kernel32.dll");
    if (kernel == NULL) return GetLastError();
    vmd_replace_file_fn replace = (vmd_replace_file_fn)GetProcAddress(kernel, "ReplaceFileW");
    if (replace == NULL) return GetLastError();
    return replace(path, temporary, backup, 0, NULL, NULL) ? ERROR_SUCCESS : GetLastError();
}
