/* Read a bounded prefix of a directory without accumulating its full listing. */
typedef void (*VMDDirectoryName)(void *, char *);

#ifdef _WIN32
#include <windows.h>

static inline int vmd_scan_directory(const wchar_t *pattern, int limit,
                                     void *context, VMDDirectoryName visit) {
	WIN32_FIND_DATAW data;
	HANDLE search = FindFirstFileW(pattern, &data);
	if (search == INVALID_HANDLE_VALUE) {
		return GetLastError() == ERROR_FILE_NOT_FOUND ? 0 : -1;
	}
	int count = 0;
	do {
		if (data.cFileName[0] == L'.') continue;
		if (++count > limit) break;
		char name[4 * MAX_PATH + 1];
		if (WideCharToMultiByte(CP_UTF8, 0, data.cFileName, -1, name, sizeof(name),
		                        NULL, NULL) > 0) {
			visit(context, name);
		}
	} while (FindNextFileW(search, &data));
	DWORD result = count > limit ? ERROR_NO_MORE_FILES : GetLastError();
	FindClose(search);
	return result == ERROR_NO_MORE_FILES ? count : -1;
}
#else
#include <dirent.h>
#include <errno.h>

static inline int vmd_scan_directory(const char *path, int limit,
                                     void *context, VMDDirectoryName visit) {
	DIR *directory = opendir(path);
	if (!directory) return -1;
	int count = 0;
	int failed = 0;
	for (;;) {
		errno = 0;
		struct dirent *entry = readdir(directory);
		if (!entry) {
			failed = errno != 0;
			break;
		}
		if (entry->d_name[0] == '.') continue;
		if (++count > limit) break;
		visit(context, entry->d_name);
	}
	closedir(directory);
	return failed ? -1 : count;
}
#endif
