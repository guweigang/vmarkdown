#include <llama.h>

static struct llama_model_params vmd_mapped_model_params(void) {
    struct llama_model_params params = llama_model_default_params();
    // Score one passage or query at a time from the mapped GGUF weights.
    // CPU weight repacking can retain a second copy of almost the entire model.
    params.use_extra_bufts = false;
    return params;
}

// Reuse PollyTree's tokenizer, inference context and normalization.
#define llama_model_default_params vmd_mapped_model_params
#include "llama_embedding_bridge.c"
#undef llama_model_default_params
