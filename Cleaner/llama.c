#include <llama.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { INPUT = 1024, OUTPUT = 384 };

struct cleaner {
    struct llama_model *model;
    struct llama_context *ctx;
};

void polish_close(struct cleaner *c) {
    if (c->ctx) llama_free(c->ctx);
    if (c->model) llama_model_free(c->model);
    free(c);
    llama_backend_free();
}

static void log_error(enum ggml_log_level level, const char *message, void *unused) {
    (void)level; (void)message; (void)unused;
}

struct cleaner *polish_open(const char *path, size_t len) {
    struct cleaner *c = calloc(1, sizeof *c);
    if (!c) return NULL;
    llama_log_set(log_error, NULL);
#ifdef __linux__
    const char *lib = getenv("MORSE_LLAMA_LIB");
    if (!lib) { free(c); return NULL; }
    ggml_backend_load_all_from_path(lib);
#endif
    llama_backend_init();
    char *file = strndup(path, len);
    if (file) c->model = llama_model_load_from_file(file, llama_model_default_params());
    free(file);
    if (c->model) {
        struct llama_context_params params = llama_context_default_params();
        params.n_ctx = INPUT + OUTPUT;
        params.n_batch = INPUT;
        params.n_threads = params.n_threads_batch = 6;
        c->ctx = llama_init_from_model(c->model, params);
    }
    if (c->ctx) return c;
    polish_close(c);
    return NULL;
}

// A result is complete only after an end token. Never return a truncated rewrite.
int64_t polish_generate(struct cleaner *c, const char *text, size_t len, char *out, size_t cap) {
    if (len > INT32_MAX) return -1;
    const struct llama_vocab *vocab = llama_model_get_vocab(c->model);
    llama_token tokens[INPUT];
    int n = llama_tokenize(vocab, text, (int32_t)len, tokens, INPUT, true, true);
    if (n <= 0) return -1;
    llama_memory_clear(llama_get_memory(c->ctx), true);
    struct llama_sampler *sampler = llama_sampler_init_greedy();
    size_t used = 0;
    int64_t result = -1;
    for (int i = 0; i < OUTPUT; i++) {
        struct llama_batch batch = { .token = tokens, .n_tokens = n };
        if (llama_decode(c->ctx, batch) != 0) break;
        llama_token token = llama_sampler_sample(sampler, c->ctx, -1);
        if (llama_vocab_is_eog(vocab, token)) {
            result = (int64_t)used;
            break;
        }
        int bytes = llama_token_to_piece(vocab, token, out + used, (int32_t)(cap - used), 0, false);
        if (bytes < 0) break;
        used += bytes;
        tokens[0] = token;
        n = 1;
    }
    llama_sampler_free(sampler);
    return result;
}
