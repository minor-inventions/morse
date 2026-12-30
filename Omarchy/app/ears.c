// The speech engine (sherpa-onnx), through the two calls Morse needs. In C because its settings
// struct is large and changes between versions, so the compiler checks it against its own header.
#include "sherpa-onnx/c-api/c-api.h"

#include <stdio.h>
#include <string.h>

// `folder` holds the four Parakeet files. NULL if they can't be loaded.
const void *morse_ears_open(const char *folder, size_t folder_len, int32_t threads) {
    char encoder[1024], decoder[1024], joiner[1024], tokens[1024];
    int n = (int)folder_len;
    if (folder_len > 900) return NULL;
    snprintf(encoder, sizeof encoder, "%.*s/encoder.int8.onnx", n, folder);
    snprintf(decoder, sizeof decoder, "%.*s/decoder.int8.onnx", n, folder);
    snprintf(joiner, sizeof joiner, "%.*s/joiner.int8.onnx", n, folder);
    snprintf(tokens, sizeof tokens, "%.*s/tokens.txt", n, folder);

    SherpaOnnxOfflineRecognizerConfig config;
    memset(&config, 0, sizeof config);
    config.feat_config.sample_rate = 16000;
    config.feat_config.feature_dim = 80;
    config.model_config.transducer.encoder = encoder;
    config.model_config.transducer.decoder = decoder;
    config.model_config.transducer.joiner = joiner;
    config.model_config.tokens = tokens;
    config.model_config.model_type = "nemo_transducer";
    config.model_config.provider = "cpu";
    config.model_config.num_threads = threads;
    config.decoding_method = "greedy_search";
    return SherpaOnnxCreateOfflineRecognizer(&config);
}

// What was said, as UTF-8 in `out`. Its length, or -1 if it failed or `out` is too small.
int64_t morse_ears_hear(const void *ears, const float *sound, size_t count, uint8_t *out, size_t room) {
    if (count > INT32_MAX) return -1;
    const SherpaOnnxOfflineStream *stream = SherpaOnnxCreateOfflineStream(ears);
    if (!stream) return -1;
    SherpaOnnxAcceptWaveformOffline(stream, 16000, sound, (int32_t)count);
    SherpaOnnxDecodeOfflineStream(ears, stream);
    const SherpaOnnxOfflineRecognizerResult *result = SherpaOnnxGetOfflineStreamResult(stream);
    int64_t size = -1;
    if (result && result->text && strlen(result->text) <= room) {
        size = (int64_t)strlen(result->text);
        memcpy(out, result->text, (size_t)size);
    }
    if (result) SherpaOnnxDestroyOfflineRecognizerResult(result);
    SherpaOnnxDestroyOfflineStream(stream);
    return size;
}
