#pragma once
#include <stdbool.h>
#ifdef __cplusplus
extern "C" {
#endif
void *mdx_mount(void *host, const char *source, bool dark, bool wrap, bool locked, void *changed);
void *mdx_input(void);
const char *mdx_text(void);
bool mdx_focused(void);
void mdx_focus(void);
void mdx_select(int start,int length);
int mdx_offset(bool length);
void mdx_insert(const char *value);
void mdx_expand(void);
void mdx_reveal(int start,int length);
void mdx_marks(const int *values,int size);
int mdx_scroll(int target,bool horizontal);
void mdx_set(const char *source);
void mdx_reset(void);
bool mdx_history(bool redo,bool execute);
bool mdx_test_key(int code);
bool mdx_selfcheck(int op);
#ifdef __cplusplus
}
#endif
