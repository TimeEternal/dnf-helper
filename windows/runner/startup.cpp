#include "startup.h"

#include <shlobj.h>
#include <wrl/client.h>

#include <memory>
#include <string>

using Microsoft::WRL::ComPtr;

HRESULT GetStartupShortcutPath(std::filesystem::path* path) {
  PWSTR startup_folder = nullptr;
  const HRESULT result = SHGetKnownFolderPath(
      FOLDERID_Startup, KF_FLAG_CREATE, nullptr, &startup_folder);
  std::unique_ptr<wchar_t, decltype(&CoTaskMemFree)> folder(startup_folder,
                                                         CoTaskMemFree);
  if (FAILED(result)) {
    return result;
  }
  *path = std::filesystem::path(folder.get()) / L"DNF Helper (TimeEternal).lnk";
  return S_OK;
}

HRESULT GetExecutablePath(std::filesystem::path* path) {
  std::wstring buffer(32768, L'\0');
  const DWORD length =
      GetModuleFileNameW(nullptr, buffer.data(), static_cast<DWORD>(buffer.size()));
  if (length == 0) {
    return HRESULT_FROM_WIN32(GetLastError());
  }
  if (length >= buffer.size()) {
    return HRESULT_FROM_WIN32(ERROR_INSUFFICIENT_BUFFER);
  }
  buffer.resize(length);
  *path = buffer;
  return S_OK;
}

HRESULT IsStartupShortcutEnabled(const std::filesystem::path& shortcut,
                                bool* enabled) {
  const DWORD attributes = GetFileAttributesW(shortcut.c_str());
  if (attributes != INVALID_FILE_ATTRIBUTES) {
    if ((attributes & FILE_ATTRIBUTE_DIRECTORY) != 0) {
      return HRESULT_FROM_WIN32(ERROR_DIRECTORY);
    }
    *enabled = true;
    return S_OK;
  }
  const DWORD error = GetLastError();
  if (error == ERROR_FILE_NOT_FOUND || error == ERROR_PATH_NOT_FOUND) {
    *enabled = false;
    return S_OK;
  }
  return HRESULT_FROM_WIN32(error);
}

HRESULT SetStartupShortcutEnabled(const std::filesystem::path& shortcut,
                                 const std::filesystem::path& executable,
                                 bool enabled) {
  if (!enabled) {
    if (DeleteFileW(shortcut.c_str())) {
      return S_OK;
    }
    const DWORD error = GetLastError();
    return (error == ERROR_FILE_NOT_FOUND || error == ERROR_PATH_NOT_FOUND)
               ? S_OK
               : HRESULT_FROM_WIN32(error);
  }

  ComPtr<IShellLinkW> link;
  HRESULT result = CoCreateInstance(CLSID_ShellLink, nullptr,
                                    CLSCTX_INPROC_SERVER,
                                    IID_PPV_ARGS(link.GetAddressOf()));
  if (FAILED(result)) {
    return result;
  }
  result = link->SetPath(executable.c_str());
  if (FAILED(result)) {
    return result;
  }
  result = link->SetArguments(kStartupArgument);
  if (FAILED(result)) {
    return result;
  }
  result = link->SetWorkingDirectory(executable.parent_path().c_str());
  if (FAILED(result)) {
    return result;
  }
  result = link->SetShowCmd(SW_SHOWNORMAL);
  if (FAILED(result)) {
    return result;
  }

  ComPtr<IPersistFile> persist;
  result = link.As(&persist);
  if (FAILED(result)) {
    return result;
  }
  return persist->Save(shortcut.c_str(), TRUE);
}
