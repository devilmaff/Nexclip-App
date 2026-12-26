#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <ole2.h>
#include <shellapi.h>

#include <memory>
#include <string>

#include "win32_window.h"

class NexclipDropTarget;

// Hosts the Flutter desktop view, native system tray, and OLE file drag-and-drop.
class FlutterWindow : public Win32Window {
 public:
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void SetupTrayChannel();
  void SetupDragDrop();
  void CleanupDragDrop();
  void CreateTrayIcon(HWND hwnd);
  void RemoveTrayIcon();
  void ShowTrayContextMenu(HWND hwnd);
  void ShowBalloon(const std::wstring& title, const std::wstring& body);
  void RestoreFromTray();

  static constexpr UINT kTrayCallbackMessage = WM_APP + 101;
  static constexpr UINT kTrayIconId = 1001;
  static constexpr UINT kMenuOpenId = 2001;
  static constexpr UINT kMenuQuitId = 2002;

  flutter::DartProject project_;
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      tray_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      drop_channel_;
  NexclipDropTarget* drop_target_ = nullptr;
  HWND drop_hwnd_ = nullptr;
  NOTIFYICONDATAW tray_data_{};
  bool tray_created_ = false;
  bool minimize_to_tray_ = true;
  bool force_exit_ = false;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
