//go:build android || ios || (!darwin && !windows && !linux)

package media

// On Android and iOS no system player lives in this package: the app's own
// player (ExoPlayer on Android, AVPlayer on iOS) plays what the loopback proxy
// serves. Desktop Linux has its own, through GStreamer (gst_linux.go, #70);
// GOOS=android counts as linux too, so those files leave Android out.
// Desktop macOS keeps its AVFoundation implementation in the *_darwin.go files,
// which exclude ios.

// A live FLV's first playlist (flv_fmp4.go) starts at the newest keyframe of
// the CDN's GOP cache with 2.5 s after it: ExoPlayer buffers 2.5 s before it
// starts playing (DefaultLoadControl), which it would otherwise wait for.
// AVPlayer's live buffer is similar, so iOS reuses the same values.
const (
	fragStartBack = 2500 // ms
	fragStartHold = 0    // ms
)

// SupportsHEVCHardware reports true: every Android TV SoC since 2015 and every
// Apple A-series/M-series chip decode HEVC in hardware.
func SupportsHEVCHardware() bool { return true }

// SupportsAV1Hardware reports false: few TV boxes decode AV1 in hardware, and a
// software AV1 decode stalls a 4K stream. iOS asks the core for H.264/HEVC
// instead, which every supported device decodes in hardware.
func SupportsAV1Hardware() bool { return false }

// SABRSupportsAV1 mirrors SupportsAV1Hardware for the YouTube SABR path. The
// desktop app picks its own value in internal/app; the core does not need it,
// but keeping the symbol here makes the platform surface symmetric.
func SABRSupportsAV1() bool { return false }
