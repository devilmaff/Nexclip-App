#include "flutter_window.h"

#include <atomic>
#include <optional>
#include <string>
#include <vector>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"

namespace {
std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return L"";
  int size_needed = MultiByteToWideChar(
      CP_UTF8, 0, utf8.c_str(), static_cast<int>(utf8.size()), nullptr, 0);
  if (size_needed <= 0) return L"";
  std::wstring result(size_needed, 0);
  MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), static_cast<int>(utf8.size()),
                      &result[0], size_needed);
  return result;
}

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return "";
  int size_needed = WideCharToMultiByte(
      CP_UTF8, 0, wide.c_str(), static_cast<int>(wide.size()), nullptr, 0,
      nullptr, nullptr);
  if (size_needed <= 0) return "";
  std::string result(size_needed, 0);
  WideCharToMultiByte(CP_UTF8, 0, wide.c_str(), static_cast<int>(wide.size()),
                      &result[0], size_needed, nullptr, nullptr);
  return result;
}
}  // namespace

// OLE IDropTarget implementation forwarding Windows Explorer drops to Flutter.
class NexclipDropTarget : public IDropTarget {
 public:
  explicit NexclipDropTarget(
      flutter::MethodChannel<flutter::EncodableValue>* channel)
      : channel_(channel), ref_count_(1) {}

  void DetachChannel() { channel_ = nullptr; }

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid,
                                           void** ppvObject) override {
    if (ppvObject == nullptr) return E_POINTER;
    if (riid == IID_IUnknown || riid == IID_IDropTarget) {
      *ppvObject = static_cast<IDropTarget*>(this);
      AddRef();
      return S_OK;
    }
    *ppvObject = nullptr;
    return E_NOINTERFACE;
  }

  ULONG STDMETHODCALLTYPE AddRef() override { return ++ref_count_; }

  ULONG STDMETHODCALLTYPE Release() override {
    ULONG count = --ref_count_;
    if (count == 0) {
      delete this;
    }
    return count;
  }

  HRESULT STDMETHODCALLTYPE DragEnter(IDataObject* pDataObj,
                                        DWORD grfKeyState,
                                        POINTL pt,
                                        DWORD* pdwEffect) override {
    (void)grfKeyState;
    (void)pt;
    if (pdwEffect == nullptr) return E_INVALIDARG;
    has_valid_drop_ = HasDropFiles(pDataObj);
    *pdwEffect = has_valid_drop_ ? DROPEFFECT_COPY : DROPEFFECT_NONE;
    if (has_valid_drop_ && channel_ != nullptr) {
      channel_->InvokeMethod(
          "onDragState", std::make_unique<flutter::EncodableValue>(true));
    }
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE DragOver(DWORD grfKeyState,
                                       POINTL pt,
                                       DWORD* pdwEffect) override {
    (void)grfKeyState;
    (void)pt;
    if (pdwEffect == nullptr) return E_INVALIDARG;
    *pdwEffect = has_valid_drop_ ? DROPEFFECT_COPY : DROPEFFECT_NONE;
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE DragLeave() override {
    has_valid_drop_ = false;
    if (channel_ != nullptr) {
      channel_->InvokeMethod(
          "onDragState", std::make_unique<flutter::EncodableValue>(false));
    }
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE Drop(IDataObject* pDataObj,
                                   DWORD grfKeyState,
                                   POINTL pt,
                                   DWORD* pdwEffect) override {
    (void)grfKeyState;
    (void)pt;
    if (channel_ != nullptr) {
      channel_->InvokeMethod(
          "onDragState", std::make_unique<flutter::EncodableValue>(false));
    }
    has_valid_drop_ = false;

    if (pDataObj == nullptr || pdwEffect == nullptr) return E_INVALIDARG;

    FORMATETC fmt = {CF_HDROP, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
    STGMEDIUM stg{};
    if (SUCCEEDED(pDataObj->GetData(&fmt, &stg))) {
      HDROP hDrop = static_cast<HDROP>(GlobalLock(stg.hGlobal));
      if (hDrop != nullptr) {
        UINT count = DragQueryFileW(hDrop, 0xFFFFFFFF, nullptr, 0);
        flutter::EncodableList paths;
        for (UINT i = 0; i < count; ++i) {
          UINT len = DragQueryFileW(hDrop, i, nullptr, 0);
          if (len > 0) {
            std::wstring path(len + 1, L'\0');
            if (DragQueryFileW(hDrop, i, &path[0], len + 1) > 0) {
              path.resize(len);
              paths.emplace_back(WideToUtf8(path));
            }
          }
        }
        GlobalUnlock(stg.hGlobal);
        if (!paths.empty() && channel_ != nullptr) {
          channel_->InvokeMethod(
              "onFilesDropped",
              std::make_unique<flutter::EncodableValue>(paths));
        }
      }
      ReleaseStgMedium(&stg);
      *pdwEffect = DROPEFFECT_COPY;
      return S_OK;
    }

    *pdwEffect = DROPEFFECT_NONE;
    return S_OK;
  }

 private:
  static bool HasDropFiles(IDataObject* pDataObj) {
    if (pDataObj == nullptr) return false;
    FORMATETC fmt = {CF_HDROP, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
    return pDataObj->QueryGetData(&fmt) == S_OK;
  }

  flutter::MethodChannel<flutter::EncodableValue>* channel_;
  std::atomic<ULONG> ref_count_;
  bool has_valid_drop_ = false;
};

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() { CleanupDragDrop(); }

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetupTrayChannel();
  SetupDragDrop();
  CreateTrayIcon(GetHandle());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::SetupDragDrop() {
  drop_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "com.nexclip/drag_drop",
          &flutter::StandardMethodCodec::GetInstance());

  HWND view_hwnd = flutter_controller_->view()->GetNativeWindow();
  if (view_hwnd != nullptr) {
    drop_target_ = new NexclipDropTarget(drop_channel_.get());
    if (SUCCEEDED(::RegisterDragDrop(view_hwnd, drop_target_))) {
      drop_hwnd_ = view_hwnd;
    } else {
      drop_target_->Release();
      drop_target_ = nullptr;
    }
  }
}

void FlutterWindow::CleanupDragDrop() {
  if (drop_hwnd_ != nullptr) {
    ::RevokeDragDrop(drop_hwnd_);
    drop_hwnd_ = nullptr;
  }
  if (drop_target_ != nullptr) {
    drop_target_->DetachChannel();
    drop_target_->Release();
    drop_target_ = nullptr;
  }
}

void FlutterWindow::SetupTrayChannel() {
  tray_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "com.nexclip/window_tray",
          &flutter::StandardMethodCodec::GetInstance());

  tray_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const auto& method = call.method_name();
        if (method == "setMinimizeToTray") {
          if (const auto* val = std::get_if<bool>(call.arguments())) {
            minimize_to_tray_ = *val;
          }
          result->Success(flutter::EncodableValue(true));
        } else if (method == "showWindow") {
          RestoreFromTray();
          result->Success(flutter::EncodableValue(true));
        } else if (method == "hideToTray") {
          ShowWindow(GetHandle(), SW_HIDE);
          result->Success(flutter::EncodableValue(true));
        } else if (method == "showBalloon") {
          std::wstring title = L"NEXCLIP";
          std::wstring body = L"";
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto t_it = args->find(flutter::EncodableValue("title"));
            if (t_it != args->end()) {
              if (const auto* s = std::get_if<std::string>(&t_it->second)) {
                title = Utf8ToWide(*s);
              }
            }
            auto b_it = args->find(flutter::EncodableValue("body"));
            if (b_it != args->end()) {
              if (const auto* s = std::get_if<std::string>(&b_it->second)) {
                body = Utf8ToWide(*s);
              }
            }
          }
          ShowBalloon(title, body);
          result->Success(flutter::EncodableValue(true));
        } else if (method == "exitApp") {
          force_exit_ = true;
          RemoveTrayIcon();
          DestroyWindow(GetHandle());
          result->Success(flutter::EncodableValue(true));
        } else {
          result->NotImplemented();
        }
      });
}

void FlutterWindow::CreateTrayIcon(HWND hwnd) {
  if (tray_created_ || hwnd == nullptr) return;
  ZeroMemory(&tray_data_, sizeof(tray_data_));
  tray_data_.cbSize = sizeof(NOTIFYICONDATAW);
  tray_data_.hWnd = hwnd;
  tray_data_.uID = kTrayIconId;
  tray_data_.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  tray_data_.uCallbackMessage = kTrayCallbackMessage;
  tray_data_.hIcon =
      LoadIcon(GetModuleHandle(nullptr), MAKEINTRESOURCE(IDI_APP_ICON));
  wcsncpy_s(tray_data_.szTip, L"NEXCLIP - Your Clipboard. Everywhere.",
            _TRUNCATE);
  tray_created_ = Shell_NotifyIconW(NIM_ADD, &tray_data_) == TRUE;
}

void FlutterWindow::RemoveTrayIcon() {
  if (!tray_created_) return;
  Shell_NotifyIconW(NIM_DELETE, &tray_data_);
  tray_created_ = false;
}

void FlutterWindow::ShowBalloon(const std::wstring& title,
                                const std::wstring& body) {
  if (!tray_created_) return;
  NOTIFYICONDATAW balloon = tray_data_;
  balloon.uFlags = NIF_INFO;
  balloon.dwInfoFlags = NIIF_INFO;
  wcsncpy_s(balloon.szInfoTitle, title.c_str(), _TRUNCATE);
  wcsncpy_s(balloon.szInfo, body.c_str(), _TRUNCATE);
  Shell_NotifyIconW(NIM_MODIFY, &balloon);
}

void FlutterWindow::RestoreFromTray() {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr) return;
  ShowWindow(hwnd, SW_RESTORE);
  ShowWindow(hwnd, SW_SHOW);
  SetForegroundWindow(hwnd);
}

void FlutterWindow::ShowTrayContextMenu(HWND hwnd) {
  HMENU menu = CreatePopupMenu();
  if (menu == nullptr) return;
  AppendMenuW(menu, MF_STRING, kMenuOpenId, L"Open NEXCLIP");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kMenuQuitId, L"Quit NEXCLIP");

  POINT cursor;
  GetCursorPos(&cursor);
  SetForegroundWindow(hwnd);
  UINT cmd = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_NONOTIFY, cursor.x,
                            cursor.y, 0, hwnd, nullptr);
  DestroyMenu(menu);

  if (cmd == kMenuOpenId) {
    RestoreFromTray();
  } else if (cmd == kMenuQuitId) {
    force_exit_ = true;
    RemoveTrayIcon();
    DestroyWindow(hwnd);
  }
}

void FlutterWindow::OnDestroy() {
  CleanupDragDrop();
  RemoveTrayIcon();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
    case WM_CLOSE:
      if (minimize_to_tray_ && !force_exit_) {
        ShowWindow(hwnd, SW_HIDE);
        ShowBalloon(L"NEXCLIP is running in the tray",
                    L"Clipboard sync stays active in the background.");
        return 0;
      }
      break;
    case kTrayCallbackMessage:
      if (lparam == WM_LBUTTONDBLCLK || lparam == WM_LBUTTONUP) {
        RestoreFromTray();
      } else if (lparam == WM_RBUTTONUP || lparam == WM_CONTEXTMENU) {
        ShowTrayContextMenu(hwnd);
      }
      return 0;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
