#include <quickjs.h>

static inline void vmd_disable_script_imports(void *context) {
    JS_SetModuleLoaderFunc(JS_GetRuntime((JSContext *)context), NULL, NULL, NULL);
}
