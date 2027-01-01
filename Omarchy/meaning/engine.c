#include <llama.h>
#include <stdlib.h>
#include <string.h>

enum { TOKENS = 2048, MAX_BYTES = 65536 };

struct meaning {
    struct llama_model *model;
    struct llama_context *ctx;
    struct llama_batch_ext *batch;
};

void meaning_close(struct meaning *m) {
    if (m->batch) llama_batch_ext_free(m->batch);
    if (m->ctx) llama_free(m->ctx);
    if (m->model) llama_model_free(m->model);
    free(m);
    llama_backend_free();
}

static void quiet(enum ggml_log_level level, const char *message, void *unused) {
    (void)level; (void)message; (void)unused;
}

struct meaning *meaning_open(const char *path, size_t len) {
    const char *lib = getenv("MORSE_LLAMA_LIB");
    if (!lib) return NULL;
    struct meaning *m = calloc(1, sizeof *m);
    if (!m) return NULL;
    llama_log_set(quiet, NULL);
    ggml_backend_load_all_from_path(lib);
    llama_backend_init();
    char *file = strndup(path, len);
    struct llama_model_params model = llama_model_default_params();
    model.n_gpu_layers = 0;
    if (file) m->model = llama_model_load_from_file(file, model);
    free(file);
    if (m->model) {
        struct llama_context_params params = llama_context_default_params();
        params.n_ctx = params.n_batch = params.n_ubatch = TOKENS;
        params.n_threads = params.n_threads_batch = 6;
        params.embeddings = true;
        params.pooling_type = LLAMA_POOLING_TYPE_MEAN;
        m->ctx = llama_init_from_model(m->model, params);
    }
    if (m->ctx) m->batch = llama_batch_ext_init(m->ctx);
    if (m->batch) return m;
    meaning_close(m);
    return NULL;
}

int64_t meaning_embed(struct meaning *m, const char *text, size_t len, float *out, size_t cap) {
    int dims = llama_model_n_embd_out(m->model);
    // A single word can be arbitrarily long. Bound tokenization itself and reject partial passages.
    if (dims <= 0 || (size_t)dims > cap || len > MAX_BYTES) return -1;
    llama_token tokens[TOKENS];
    int n = llama_tokenize(llama_model_get_vocab(m->model), text, (int32_t)len, tokens, TOKENS, true, false);
    if (n <= 0) return -1;
    llama_memory_t memory = llama_get_memory(m->ctx);
    if (memory) llama_memory_clear(memory, true);
    llama_batch_ext_clear(m->batch);
    for (llama_pos i = 0; i < n; ++i) {
        if (llama_batch_ext_add_token(m->batch, 0, tokens[i]) != i ||
            !llama_batch_ext_set_pos(m->batch, i, &i) ||
            !llama_batch_ext_set_output_embd(m->batch, i, true)) return -1;
    }
    enum llama_process_type pass = llama_model_has_encoder(m->model) ? LLAMA_PROCESS_TYPE_ENCODE : LLAMA_PROCESS_TYPE_DECODE;
    if (llama_process(m->ctx, pass, m->batch) != 0) return -1;
    const float *values = llama_get_embeddings_seq(m->ctx, 0);
    if (!values) return -1;
    memcpy(out, values, dims * sizeof *out);
    return dims;
}
