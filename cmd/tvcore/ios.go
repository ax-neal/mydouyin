//go:build ios

// Older iOS releases ship a root store that predates modern CAs.
//go:debug x509usefallbackroots=1

// Command tvcore's iOS entry point. Build with ios/build-ios-core.sh
// using -buildmode=c-archive so Swift can link libmydouyin_core.a directly.
// The exported C functions mirror the Android JNI bridge in main.go.
package main

/*
#include <stdlib.h>
*/
import "C"

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"runtime/debug"
	"sync"
	"unsafe"

	"douyin/internal/core"

	_ "golang.org/x/crypto/x509roots/fallback" // Registers the CA bundle used by Go HTTPS clients.
)

var (
	iosMu      sync.Mutex
	iosRunning *core.Core
)

//export MyDouyinStartCore
func MyDouyinStartCore(dataDir, cacheDir, configJSON *C.char) *C.char {
	info := startIOSCore(C.GoString(dataDir), C.GoString(cacheDir), C.GoString(configJSON))
	b, _ := json.Marshal(info)
	return C.CString(string(b))
}

//export MyDouyinFreeString
func MyDouyinFreeString(s *C.char) {
	C.free(unsafe.Pointer(s))
}

func startIOSCore(dataDir, cacheDir, configJSON string) (out core.Info) {
	defer func() {
		if r := recover(); r != nil {
			out = core.Info{Error: fmt.Sprint("core panic: ", r)}
		}
	}()
	iosMu.Lock()
	defer iosMu.Unlock()
	if iosRunning != nil {
		return iosRunning.Info()
	}
	if f, err := os.OpenFile(filepath.Join(dataDir, "crash.log"), os.O_CREATE|os.O_TRUNC|os.O_WRONLY, 0o600); err == nil {
		_ = debug.SetCrashOutput(f, debug.CrashOptions{})
		f.Close()
		debug.SetTraceback("all")
	}
	var cfg core.Config
	if configJSON != "" {
		if err := json.Unmarshal([]byte(configJSON), &cfg); err != nil {
			return core.Info{Error: "configJson: " + err.Error()}
		}
	}
	// iOS devices have 2-6 GB, but keep the core lean beside AVFoundation's decoder.
	debug.SetGCPercent(25)
	debug.SetMemoryLimit(160 << 20)
	c, err := core.Start(dataDir, cacheDir, cfg)
	if err != nil {
		return core.Info{Error: err.Error()}
	}
	iosRunning = c
	return c.Info()
}

//export MyDouyinStopCore
func MyDouyinStopCore() {
	iosMu.Lock()
	defer iosMu.Unlock()
	if iosRunning != nil {
		iosRunning.Stop()
		iosRunning = nil
	}
}

//export MyDouyinTrimMemory
func MyDouyinTrimMemory() {
	iosMu.Lock()
	c := iosRunning
	iosMu.Unlock()
	if c != nil {
		c.Trim(0)
	} else {
		debug.FreeOSMemory()
	}
}

func main() {}
