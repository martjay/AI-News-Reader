#include <flutter/encodable_value.h>
#include <flutter/event_channel.h>

#include <windows.h>

#include <atomic>
#include <functional>
#include <memory>
#include <mutex>
#include <utility>
#include <vector>

using namespace flutter;

constexpr UINT kAudioplayersWake = WM_APP + 0x415;

inline HWND& AudioplayersUiWindow() {
  static HWND hwnd = nullptr;
  return hwnd;
}

inline DWORD& AudioplayersUiThread() {
  static DWORD thread = 0;
  return thread;
}

inline std::mutex& AudioplayersWakeMutex() {
  static std::mutex mutex;
  return mutex;
}

inline std::vector<std::function<void()>>& AudioplayersWakeQueue() {
  static std::vector<std::function<void()>> queue;
  return queue;
}

inline void DrainAudioplayersWake() {
  std::vector<std::function<void()>> local;
  {
    std::lock_guard<std::mutex> lock(AudioplayersWakeMutex());
    local.swap(AudioplayersWakeQueue());
  }
  for (auto& task : local) {
    task();
  }
}

inline LRESULT CALLBACK AudioplayersWakeWndProc(HWND hwnd,
                                                UINT message,
                                                WPARAM wparam,
                                                LPARAM lparam) {
  if (message == kAudioplayersWake) {
    DrainAudioplayersWake();
    return 0;
  }
  return DefWindowProcW(hwnd, message, wparam, lparam);
}

// A message-only window owned by the UI thread. Posting to the Flutter view
// HWND does not work: that handle is a child, and the plugin window-proc
// delegate only runs for the top-level frame.
inline void EnsureAudioplayersWakeWindow() {
  if (AudioplayersUiWindow() != nullptr) return;
  AudioplayersUiThread() = GetCurrentThreadId();
  WNDCLASSW windowClass = {};
  windowClass.lpfnWndProc = AudioplayersWakeWndProc;
  windowClass.hInstance = GetModuleHandleW(nullptr);
  windowClass.lpszClassName = L"InkbriefAudioplayersWake";
  RegisterClassW(&windowClass);
  AudioplayersUiWindow() =
      CreateWindowExW(0, windowClass.lpszClassName, L"", 0, 0, 0, 0, 0,
                      HWND_MESSAGE, nullptr, windowClass.hInstance, nullptr);
}

inline void PostAudioplayersWake(std::function<void()> task) {
  {
    std::lock_guard<std::mutex> lock(AudioplayersWakeMutex());
    AudioplayersWakeQueue().push_back(std::move(task));
  }
  const HWND hwnd = AudioplayersUiWindow();
  if (hwnd != nullptr) {
    PostMessage(hwnd, kAudioplayersWake, 0, 0);
  }
}

template <typename T = EncodableValue>
class EventStreamHandler : public StreamHandler<T> {
 public:
  EventStreamHandler() : alive_(std::make_shared<std::atomic<bool>>(true)) {}

  virtual ~EventStreamHandler() { alive_->store(false); }

  void Success(std::unique_ptr<T> data) {
    if (data == nullptr) return;
    if (GetCurrentThreadId() == AudioplayersUiThread()) {
      DeliverSuccess(*data);
      return;
    }
    T copy = *data;
    auto alive = alive_;
    PostAudioplayersWake([this, alive, copy = std::move(copy)]() mutable {
      if (!alive->load()) return;
      DeliverSuccess(copy);
    });
  }

  void Error(const std::string& error_code,
             const std::string& error_message,
             const T& error_details) {
    if (GetCurrentThreadId() == AudioplayersUiThread()) {
      DeliverError(error_code, error_message, error_details);
      return;
    }
    auto alive = alive_;
    PostAudioplayersWake([this, alive, error_code, error_message,
                          error_details]() {
      if (!alive->load()) return;
      DeliverError(error_code, error_message, error_details);
    });
  }

  void DeliverSuccess(const T& data) {
    std::unique_lock<std::mutex> lock(m_mtx);
    if (m_sink.get()) m_sink.get()->Success(data);
  }

  void DeliverError(const std::string& error_code,
                    const std::string& error_message,
                    const T& error_details) {
    std::unique_lock<std::mutex> lock(m_mtx);
    if (m_sink.get())
      m_sink.get()->Error(error_code, error_message, error_details);
  }

 protected:
  std::unique_ptr<StreamHandlerError<T>> OnListenInternal(
      const T* arguments,
      std::unique_ptr<EventSink<T>>&& events) override {
    std::unique_lock<std::mutex> _ul(m_mtx);
    m_sink = std::move(events);
    return nullptr;
  }

  std::unique_ptr<StreamHandlerError<T>> OnCancelInternal(
      const T* arguments) override {
    std::unique_lock<std::mutex> _ul(m_mtx);
    m_sink.release();
    return nullptr;
  }

 private:
  std::shared_ptr<std::atomic<bool>> alive_;
  std::mutex m_mtx;
  std::unique_ptr<EventSink<T>> m_sink;
};