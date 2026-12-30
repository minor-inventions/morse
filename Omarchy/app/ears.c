// The speech engine (transcribe.cpp), through the two calls Morse needs. In C because its settings
// structs change between versions, so the compiler checks them against its own header.
#include "transcribe.h"

#include <stdlib.h>
#include <string.h>

#define MOST_WORDS 100

struct ears {
    char *model;
    int threads;
    bool cpu;
    struct transcribe_session *session;
};

// Its messages can quote the user's words.
static void quiet(transcribe_log_level level, const char *text, void *data) { (void)level, (void)text, (void)data; }

static bool load(struct ears *ears) {
    struct transcribe_model_load_params model;
    struct transcribe_session_params session;
    transcribe_model_load_params_init(&model);
    transcribe_session_params_init(&session);
    if (ears->cpu) model.backend = TRANSCRIBE_BACKEND_CPU;
    session.n_threads = ears->threads;
    ears->session = NULL;
    return transcribe_open(ears->model, &model, &session, &ears->session) == TRANSCRIBE_OK;
}

// `model` is the path of the model's one file. It runs on the graphics chip, or the processor
// without one. NULL if it can't be loaded.
void *morse_ears_open(const char *model, size_t size, int32_t threads) {
    transcribe_log_set(quiet, NULL);
    struct ears *ears = calloc(1, sizeof *ears);
    if (!ears) return NULL;
    ears->model = strndup(model, size);
    ears->threads = threads;
    if (ears->model && transcribe_init_backends_default() == TRANSCRIBE_OK) {
        if (load(ears)) return ears;
        ears->cpu = true;
        if (load(ears)) return ears;
    }
    free(ears->model);
    free(ears);
    return NULL;
}

// What was said, as UTF-8 in `out`. Its length, or -1 if it failed or `out` is too small. `words`
// are what to listen for, a line each, the most important first.
int64_t morse_ears_hear(struct ears *ears, const float *sound, size_t count, const char *words, size_t words_size,
                        uint8_t *out, size_t room) {
    if (count > INT32_MAX) return -1;
    struct transcribe_run_params run;
    transcribe_run_params_init(&run);
    char *list = strndup(words ? words : "", words_size);
    if (!list) return -1;
    const char *terms[MOST_WORDS];
    for (char *word = strtok(list, "\n"); word && run.n_vocabulary < MOST_WORDS; word = strtok(NULL, "\n"))
        terms[run.n_vocabulary++] = word;
    run.vocabulary = terms;
    // Told nothing, Cohere guesses the language, and a few words can be too little to guess from.
    run.language = "en";
    transcribe_status status = TRANSCRIBE_ERR_BACKEND;
    if (ears->session || load(ears)) status = transcribe_run(ears->session, sound, (int)count, &run);
    // A word the engine refuses, such as one with its own "<blank>" in it, must not cost the take.
    if (status == TRANSCRIBE_ERR_INVALID_ARG && run.n_vocabulary) {
        run.n_vocabulary = 0;
        status = transcribe_run(ears->session, sound, (int)count, &run);
    }
    // The graphics chip can fail, be reset or run out of memory. What was said matters more than speed.
    if ((status == TRANSCRIBE_ERR_BACKEND || status == TRANSCRIBE_ERR_OOM) && !ears->cpu) {
        transcribe_close(ears->session);
        ears->cpu = true;
        if (load(ears)) status = transcribe_run(ears->session, sound, (int)count, &run);
    }
    free(list);
    if (status != TRANSCRIBE_OK) return -1;
    const char *text = transcribe_full_text(ears->session);
    size_t size = text ? strlen(text) : 0;
    if (size > room) return -1;
    memcpy(out, text ? text : "", size);
    return (int64_t)size;
}
