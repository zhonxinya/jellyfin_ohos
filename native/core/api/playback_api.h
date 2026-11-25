#ifndef JELLYFIN_CORE_API_PLAYBACK_API_H
#define JELLYFIN_CORE_API_PLAYBACK_API_H

#include "api_client.h"
#include "device_profile.h"
#include "playback_resolve.h"

#include <string>

namespace jellyfin {
namespace api {

struct PlaybackInfoOptions {
    int audioStreamIndex = -1;
    int subtitleStreamIndex = -1;
    int maxStreamingBitrate = 0;
    bool enableDirectPlay = true;
    bool enableDirectStream = true;
    bool enableTranscoding = true;
    /**
     * 是否随请求带上 `DeviceProfile`（默认带）。
     *
     * 带：服务端知道本机**不能**直接播的编码（当前是 AV1），会返回 TranscodingUrl 转码播放。
     * 不带：服务端假定"什么都能直连"（本工程改造前的行为）。
     * 保底路径：带了 DeviceProfile 却拿不到任何可用 URL（服务端没装/没开转码）时，
     * 调用方应把这一项置 false 重试一次 —— 退回直连 + 本机软解，而不是报错。
     */
    bool includeDeviceProfile = true;
    /** 设备能力（仅在 includeDeviceProfile=true 时使用） */
    ClientPlaybackCapabilities capabilities;
    /**
     * 从该位置起播（ticks，1 tick = 100ns；0 = 不指定）。
     *
     * 为什么需要（设备实测）：Android TV 上系统 MediaPlayer 对 HLS 的 seek 不可靠 ——
     * 要么无声忽略（《功夫》9:55 续播实际从 0 播起），要么直接打崩会话
     * （《刘备》LEFT 快进 `MediaPlayer error what=-38`）。带上它后服务端把起点
     * 编进 TranscodingUrl（10.8 服务端 StreamInfo.BuildParams 写入 StartTimeTicks 参数
     * → ffmpeg `-ss` 断点起转），播放器拿到的是"天生就从断点开始"的流，无需本地 seek。
     * 服务端同时回显 MediaSources[0].StartPositionTicks。
     */
    long long startTimeTicks = 0;
};

ApiResult getPlaybackInfo(JellyfinApiClient &client, const std::string &itemId,
                          const std::string &userId);
ApiResult postPlaybackInfo(JellyfinApiClient &client, const std::string &itemId,
                           const std::string &userId, const PlaybackInfoOptions &options);
ApiResult reportPlaybackStart(JellyfinApiClient &client, const nlohmann::json &body);
ApiResult reportPlaybackProgress(JellyfinApiClient &client, const nlohmann::json &body);
ApiResult reportPlaybackStopped(JellyfinApiClient &client, const nlohmann::json &body);

} // namespace api
} // namespace jellyfin

#endif /* JELLYFIN_CORE_API_PLAYBACK_API_H */
