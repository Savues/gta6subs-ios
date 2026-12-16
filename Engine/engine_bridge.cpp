#include "engine_bridge.h"

#include "fp_index.hpp"
#include "recognition_session.hpp"

#include <algorithm>
#include <cstring>
#include <memory>
#include <string>
#include <vector>

namespace {

using IndexHandle = std::shared_ptr<gamesub::FpIndex>;

void copy_err(char* err, int32_t errlen, const std::string& text) {
    if (!err || errlen <= 0) return;
    std::strncpy(err, text.c_str(), static_cast<size_t>(errlen) - 1);
    err[errlen - 1] = '\0';
}

}  // namespace

extern "C" {

GSIndex gs_index_open(const char* path, char* err, int32_t errlen) {
    try {
        if (!path) return nullptr;
        auto idx = std::make_shared<gamesub::FpIndex>();
        std::string e;
        if (!idx->open(std::string(path), e)) {
            copy_err(err, errlen, e.empty() ? "open failed" : e);
            return nullptr;
        }
        return new IndexHandle(std::move(idx));
    } catch (const std::exception& ex) {
        copy_err(err, errlen, ex.what());
        return nullptr;
    } catch (...) {
        copy_err(err, errlen, "unknown error");
        return nullptr;
    }
}

void gs_index_set_durations(GSIndex handle, const double* durations, int32_t count) {
    if (!handle || !durations || count <= 0) return;
    auto* idx = static_cast<IndexHandle*>(handle);
    (*idx)->set_track_durations(std::vector<double>(durations, durations + count));
}

void gs_index_close(GSIndex handle) {
    delete static_cast<IndexHandle*>(handle);
}

GSSession gs_session_create(GSIndex* indices, const int32_t* roles, int32_t count,
                            int32_t sample_rate, int32_t channels) {
    try {
        std::vector<std::shared_ptr<gamesub::FpIndex>> idxs;
        std::vector<int> rls;
        if (indices && count > 0) {
            idxs.reserve(static_cast<size_t>(count));
            rls.reserve(static_cast<size_t>(count));
            for (int32_t i = 0; i < count; ++i) {
                if (!indices[i]) continue;
                auto* h = static_cast<IndexHandle*>(indices[i]);
                idxs.push_back(*h);
                rls.push_back(roles ? static_cast<int>(roles[i]) : 0);
            }
        }
        auto* sess = new gamesub::RecognitionSession(std::move(idxs),
                                                    static_cast<int>(sample_rate),
                                                    static_cast<int>(channels),
                                                    std::move(rls));
        return sess;
    } catch (...) {
        return nullptr;
    }
}

void gs_session_destroy(GSSession session) {
    delete static_cast<gamesub::RecognitionSession*>(session);
}

void gs_session_configure(GSSession session, double silence_db, int32_t min_votes,
                          double margin, double mic_gain) {
    if (!session) return;
    static_cast<gamesub::RecognitionSession*>(session)
        ->configure(silence_db, static_cast<int>(min_votes), margin, mic_gain);
}

void gs_session_configure_advanced(GSSession session, int32_t sensitivity, int32_t mic_policy) {
    if (!session) return;
    static_cast<gamesub::RecognitionSession*>(session)
        ->configure_advanced(static_cast<int>(sensitivity), static_cast<int>(mic_policy));
}

int32_t gs_session_attach_police(GSSession session, const char* fp_index_path,
                                 const char* pack_dir, const double* durations, int32_t count,
                                 int32_t police_lib_index, char* err, int32_t errlen) {
    if (!session) return 0;
    try {
        std::vector<double> durs;
        if (durations && count > 0) durs.assign(durations, durations + count);
        std::string e;
        const bool ok = static_cast<gamesub::RecognitionSession*>(session)->attach_police(
            fp_index_path ? std::string(fp_index_path) : std::string(),
            pack_dir ? std::string(pack_dir) : std::string(),
            durs,
            static_cast<uint32_t>(police_lib_index),
            e);
        if (!ok) copy_err(err, errlen, e.empty() ? "attach_police failed" : e);
        return ok ? 1 : 0;
    } catch (const std::exception& ex) {
        copy_err(err, errlen, ex.what());
        return 0;
    } catch (...) {
        copy_err(err, errlen, "unknown error");
        return 0;
    }
}

int32_t gs_session_attach_npc(GSSession session, const char* conversations_path,
                              char* err, int32_t errlen) {
    if (!session || !conversations_path) return 0;
    try {
        std::string e;
        const bool ok = static_cast<gamesub::RecognitionSession*>(session)
                            ->attach_npc_conversations(std::string(conversations_path), e);
        if (!ok) copy_err(err, errlen, e.empty() ? "attach_npc failed" : e);
        return ok ? 1 : 0;
    } catch (...) {
        copy_err(err, errlen, "unknown error");
        return 0;
    }
}

void gs_session_set_police_min_votes(GSSession session, int32_t votes) {
    if (!session) return;
    static_cast<gamesub::RecognitionSession*>(session)->set_police_min_votes(static_cast<int>(votes));
}

void gs_session_set_police_enabled(GSSession session, int32_t enabled) {
    if (!session) return;
    static_cast<gamesub::RecognitionSession*>(session)->set_police_enabled(enabled != 0);
}

void gs_session_reset(GSSession session) {
    if (!session) return;
    static_cast<gamesub::RecognitionSession*>(session)->reset();
}

void gs_session_push_interleaved_float(GSSession session, const float* samples, int32_t frames) {
    if (!session || !samples || frames <= 0) return;
    static_cast<gamesub::RecognitionSession*>(session)
        ->push_interleaved_float(samples, static_cast<size_t>(frames));
}

void gs_session_push_interleaved_pcm16(GSSession session, const int16_t* samples, int32_t frames) {
    if (!session || !samples || frames <= 0) return;
    static_cast<gamesub::RecognitionSession*>(session)
        ->push_interleaved_pcm16(samples, static_cast<size_t>(frames));
}

void gs_session_step(GSSession session, double now_sec, double* out) {
    if (!session || !out) return;
    const auto snap = static_cast<gamesub::RecognitionSession*>(session)->step(now_sec);
    out[0] = static_cast<double>(snap.state);
    out[1] = static_cast<double>(snap.track_n);
    out[2] = snap.pos_sec;
    out[3] = snap.confidence;
    out[4] = static_cast<double>(snap.votes);
    out[5] = snap.level_db;
    out[6] = snap.match_ms;
    out[7] = static_cast<double>(snap.revision);
    out[8] = static_cast<double>(snap.lib_index);
    out[9] = static_cast<double>(snap.active_domain);
    out[10] = static_cast<double>(snap.match_stage);
    out[11] = static_cast<double>(snap.hit_view_id);
    out[12] = static_cast<double>(snap.effective_channels);
    out[13] = static_cast<double>(snap.physical_channels);
    out[14] = snap.fake_stereo ? 1.0 : 0.0;
    out[15] = snap.tau_samples;
    out[16] = snap.tau_ms;
    out[17] = snap.coherence;
    out[18] = snap.voice_snr_db;
    out[19] = snap.step_ema_ms;
    out[20] = static_cast<double>(snap.throttle_level);
    out[21] = static_cast<double>(snap.worker_threads);
    out[28] = snap.rarity;
    out[22] = snap.ctx_active ? 1.0 : 0.0;
    out[23] = static_cast<double>(snap.ctx_slot);
    // 后台域（电台/音乐）：与前景（警频/NPC）同时存在时用于双行字幕
    out[24] = static_cast<double>(snap.bg_state);
    out[25] = static_cast<double>(snap.bg_lib_index);
    out[26] = static_cast<double>(snap.bg_track_n);
    out[27] = snap.bg_pos_sec;
}

int32_t gs_session_debug_report(GSSession session, char* buf, int32_t buflen) {
    if (!session || !buf || buflen <= 0) return 0;
    try {
        const std::string report =
            static_cast<gamesub::RecognitionSession*>(session)->drain_debug_report();
        const int32_t n = static_cast<int32_t>(
            std::min<size_t>(report.size(), static_cast<size_t>(buflen) - 1));
        std::memcpy(buf, report.data(), static_cast<size_t>(n));
        buf[n] = '\0';
        return n;
    } catch (...) {
        buf[0] = '\0';
        return 0;
    }
}

}  // extern "C"
