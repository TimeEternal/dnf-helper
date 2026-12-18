#ifndef RUNNER_STARTUP_H_
#define RUNNER_STARTUP_H_

#include <windows.h>

#include <filesystem>

inline constexpr wchar_t kStartupArgument[] = L"--start-in-tray";

// The startup shortcut belongs to the current Windows user.
HRESULT GetStartupShortcutPath(std::filesystem::path* path);
HRESULT GetExecutablePath(std::filesystem::path* path);
HRESULT IsStartupShortcutEnabled(const std::filesystem::path& shortcut,
                                bool* enabled);
HRESULT SetStartupShortcutEnabled(const std::filesystem::path& shortcut,
                                 const std::filesystem::path& executable,
                                 bool enabled);

#endif  // RUNNER_STARTUP_H_
