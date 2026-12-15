#ifndef GS_ENGINE_BRIDGE_H
#define GS_ENGINE_BRIDGE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef void* GSIndex;
typedef void* GSSession;

GSIndex gs_index_open(const char* path, char* err, int32_t errlen);
void gs_index_set_durations(GSIndex handle, const double* durations, int32_t count);
void gs_index_close(GSIndex handle);

GSSession gs_session_create(GSIndex* indices, const int32_t* roles, int32_t count,
                            int32_t sample_rate, int32_t channels);
void gs_session_destroy(GSSession session);

void gs_session_configure(GSSession session, double silence_db, int32_t min_votes,
                          double margin, double mic_gain);
void gs_session_configure_advanced(GSSession session, int32_t sensitivity, int32_t mic_policy);

int32_t gs_session_attach_police(GSSession session, const char* fp_index_path,
                                 const char* pack_dir, const double* durations, int32_t count,
                                 int32_t police_lib_index, char* err, int32_t errlen);

int32_t gs_session_attach_npc(GSSession session, const char* conversations_path,
                              char* err, int32_t errlen);

void gs_session_set_police_enabled(GSSession session, int32_t enabled);
void gs_session_set_police_min_votes(GSSession session, int32_t votes);
void gs_session_reset(GSSession session);

void gs_session_push_interleaved_float(GSSession session, const float* samples, int32_t frames);
void gs_session_push_interleaved_pcm16(GSSession session, const int16_t* samples, int32_t frames);

void gs_session_step(GSSession session, double now_sec, double* out /* 28 doubles */);

int32_t gs_session_debug_report(GSSession session, char* buf, int32_t buflen);

#ifdef __cplusplus
}
#endif

#endif
