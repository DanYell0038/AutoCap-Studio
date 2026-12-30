#pragma once

// Minimal ATL string conversion shim (CA2W / CW2A) used ONLY when Visual Studio
// Build Tools is installed without the optional ATL C++ headers.
// Compiles cleanly under /W4 /WX without external ATL dependencies.

#include <windows.h>

#include <string>

class CA2W {
 public:
  explicit CA2W(LPCSTR psz, UINT code_page = CP_ACP) : m_psz(nullptr) {
    if (psz != nullptr && psz[0] != '\0') {
      const int needed = MultiByteToWideChar(code_page, 0, psz, -1, nullptr, 0);
      if (needed > 1) {
        buffer_.resize(static_cast<size_t>(needed));
        MultiByteToWideChar(code_page, 0, psz, -1, buffer_.data(), needed);
        buffer_.pop_back();
      }
    }
    m_psz = buffer_.data();
  }

  operator LPCWSTR() const noexcept { return m_psz; }
  operator LPWSTR() const noexcept { return m_psz; }

  LPWSTR m_psz;

 private:
  std::wstring buffer_;
};

class CW2A {
 public:
  explicit CW2A(LPCWSTR psz, UINT code_page = CP_ACP) : m_psz(nullptr) {
    if (psz != nullptr && psz[0] != L'\0') {
      const int needed = WideCharToMultiByte(
          code_page, 0, psz, -1, nullptr, 0, nullptr, nullptr);
      if (needed > 1) {
        buffer_.resize(static_cast<size_t>(needed));
        WideCharToMultiByte(
            code_page, 0, psz, -1, buffer_.data(), needed, nullptr, nullptr);
        buffer_.pop_back();
      }
    }
    m_psz = buffer_.data();
  }

  operator LPCSTR() const noexcept { return m_psz; }
  operator LPSTR() const noexcept { return m_psz; }

  LPSTR m_psz;

 private:
  std::string buffer_;
};
