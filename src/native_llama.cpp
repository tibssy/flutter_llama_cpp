#include <string>
#include <vector>
#include <cstring>
#include <android/log.h>
#include "include/llama.h"
#include "common/common.h"

#define LOG_TAG "NativeLlama"
#define LOGD(...) __android_log_print(ANDROID_LOG_DEBUG, LOG_TAG, __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, __VA_ARGS__)

static llama_model* model = nullptr;
static llama_context* ctx = nullptr;

extern "C" {

int load_model(const char* model_path) {
    if (model) llama_model_free(model);
    if (ctx) llama_free(ctx);

    llama_model_params model_params = llama_model_default_params();
    model = llama_model_load_from_file(model_path, model_params);
    if (!model) {
        LOGE("Failed to load model");
        return -1;
    }

    llama_context_params ctx_params = llama_context_default_params();
    ctx_params.n_ctx = 2048;
    ctx_params.n_batch = 512;
    ctx_params.n_threads = 4;
    ctx_params.n_threads_batch = 4;
    
    ctx = llama_init_from_model(model, ctx_params);
    if (!ctx) {
        LOGE("Failed to create context");
        return -1;
    }

    LOGD("Model loaded successfully (Bare Metal Mode)");
    return 0;
}

typedef void (*TokenCallback)(const char* text);

void generate_text(const char* prompt, const char* stop_word, TokenCallback callback) {
    if (!ctx || !model) return;

    std::vector<llama_token> tokens_list;
    tokens_list = common_tokenize(ctx, prompt, true);

    llama_batch batch = llama_batch_init(2048, 0, 1); 

    for (size_t i = 0; i < tokens_list.size(); i++) {
        common_batch_add(batch, tokens_list[i], i, { 0 }, false);
    }
    batch.logits[batch.n_tokens - 1] = true;

    if (llama_decode(ctx, batch) != 0) {
        LOGE("Prompt decode failed");
        return;
    }

    int n_cur = batch.n_tokens;
    const int max_tokens = 512;
    const llama_vocab* vocab = llama_model_get_vocab(model);
    int n_vocab = llama_vocab_n_tokens(vocab);

    LOGD("Entering Bare Metal Loop...");

    // --- THIS IS THE LOOP ---
    for (int i = 0; i < max_tokens; i++) {
        float* logits = llama_get_logits_ith(ctx, batch.n_tokens - 1);

        llama_token best_token_id = 0;
        float max_val = -1e9;

        for (int v = 0; v < n_vocab; v++) {
            if (logits[v] > max_val) {
                max_val = logits[v];
                best_token_id = v;
            }
        }

        if (llama_vocab_is_eog(vocab, best_token_id)) {
            LOGD("Hit EOS. Stopping.");
            break;
        }

        char buf[256];
        int n = llama_token_to_piece(vocab, best_token_id, buf, sizeof(buf), 0, true);
        if (n < 0) n = 0; 
        std::string piece(buf, n);

        // --- LOGGING ADDED HERE ---
        LOGD("Generated: '%s'", piece.c_str());

        if (piece.find(stop_word) != std::string::npos) {
            LOGD("Hit Stop Word. Stopping.");
            break;
        }

        callback(piece.c_str());

        common_batch_clear(batch);
        common_batch_add(batch, best_token_id, n_cur, { 0 }, true);

        n_cur++;

        if (llama_decode(ctx, batch) != 0) {
            LOGE("Decode failed");
            break;
        }
    }
    
    llama_batch_free(batch);
}

}