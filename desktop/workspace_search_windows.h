#pragma once

#include <windows.h>

/* Preserve UTF-8 until a complete rg JSON record has arrived. */
static inline int vmd_read_search_pipe(void *handle, unsigned char *buffer, unsigned int capacity) {
	DWORD available = 0, received = 0;
	if (handle == NULL || !PeekNamedPipe(handle, NULL, 0, NULL, &available, NULL) || available == 0) {
		return 0;
	}
	DWORD requested = available < capacity ? available : capacity;
	return ReadFile(handle, buffer, requested, &received, NULL) ? (int)received : 0;
}

static inline void vmd_close_search_pipes(void *input, void *output, void *diagnostics) {
	if (input != NULL) CloseHandle(input);
	if (output != NULL) CloseHandle(output);
	if (diagnostics != NULL) CloseHandle(diagnostics);
}
