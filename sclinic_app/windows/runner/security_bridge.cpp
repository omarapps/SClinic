#include "security_bridge.h"

#include <windows.h>
#include <commdlg.h>
#include <wincrypt.h>
#include <winioctl.h>
#include <intrin.h>

#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <cctype>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

namespace {

constexpr char kChannelName[] = "com.suezat.sclinic/native_security";
constexpr wchar_t kRegistryAnchorSubkey[] =
    L"Software\\Suezat\\SClinic\\State";

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return std::string();
  const int len = ::WideCharToMultiByte(
      CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()),
      nullptr, 0, nullptr, nullptr);
  if (len <= 0) return std::string();
  std::string out(static_cast<size_t>(len), '\0');
  ::WideCharToMultiByte(
      CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()),
      out.data(), len, nullptr, nullptr);
  return out;
}

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  const int len = ::MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
  if (len <= 0) return std::wstring();
  std::wstring out(static_cast<size_t>(len), L'\0');
  ::MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), out.data(), len);
  return out;
}

std::string TrimAscii(const std::string& input) {
  size_t start = 0;
  while (start < input.size() &&
         std::isspace(static_cast<unsigned char>(input[start]))) {
    ++start;
  }
  size_t end = input.size();
  while (end > start &&
         std::isspace(static_cast<unsigned char>(input[end - 1]))) {
    --end;
  }
  return input.substr(start, end - start);
}

std::string UpperAscii(std::string s) {
  for (char& ch : s) {
    ch = static_cast<char>(std::toupper(static_cast<unsigned char>(ch)));
  }
  return s;
}

bool IsPlaceholderValue(const std::string& raw) {
  const std::string upper = UpperAscii(TrimAscii(raw));
  if (upper.empty()) return true;
  if (upper == "TO BE FILLED BY O.E.M." ||
      upper == "TO BE FILLED BY OEM" ||
      upper == "DEFAULT STRING" ||
      upper == "NONE" ||
      upper == "NOT SPECIFIED" ||
      upper == "NOT APPLICABLE" ||
      upper == "N/A" ||
      upper == "NULL" ||
      upper == "0" ||
      upper == "00000000" ||
      upper == "123456789") {
    return true;
  }
  return false;
}

std::string BytesToBase64(const std::vector<BYTE>& bytes) {
  if (bytes.empty()) return std::string();
  DWORD out_len = 0;
  if (!::CryptBinaryToStringA(
          bytes.data(), static_cast<DWORD>(bytes.size()),
          CRYPT_STRING_BASE64 | CRYPT_STRING_NOCRLF, nullptr, &out_len)) {
    return std::string();
  }
  std::string out(static_cast<size_t>(out_len), '\0');
  if (!::CryptBinaryToStringA(
          bytes.data(), static_cast<DWORD>(bytes.size()),
          CRYPT_STRING_BASE64 | CRYPT_STRING_NOCRLF, out.data(), &out_len)) {
    return std::string();
  }
  while (!out.empty() && out.back() == '\0') {
    out.pop_back();
  }
  return out;
}

bool Base64ToBytes(const std::string& b64, std::vector<BYTE>& out) {
  out.clear();
  if (b64.empty()) return true;
  DWORD out_len = 0;
  if (!::CryptStringToBinaryA(
          b64.data(), static_cast<DWORD>(b64.size()), CRYPT_STRING_BASE64,
          nullptr, &out_len, nullptr, nullptr)) {
    return false;
  }
  out.resize(static_cast<size_t>(out_len));
  if (!::CryptStringToBinaryA(
          b64.data(), static_cast<DWORD>(b64.size()), CRYPT_STRING_BASE64,
          out.data(), &out_len, nullptr, nullptr)) {
    out.clear();
    return false;
  }
  out.resize(static_cast<size_t>(out_len));
  return true;
}

std::string ReadSmbiosString(const std::vector<BYTE>& table,
                             size_t strings_offset,
                             uint8_t index) {
  if (index == 0 || strings_offset >= table.size()) return std::string();
  size_t pos = strings_offset;
  uint8_t current = 1;
  while (pos < table.size()) {
    if (table[pos] == 0) {
      break;
    }
    const size_t start = pos;
    while (pos < table.size() && table[pos] != 0) {
      ++pos;
    }
    if (current == index) {
      return TrimAscii(std::string(
          reinterpret_cast<const char*>(table.data() + start), pos - start));
    }
    ++pos;
    ++current;
  }
  return std::string();
}

void ReadSmbiosIdentifiers(std::string& mb_uuid_out,
                           std::string& board_serial_out) {
  const DWORD buf_size = ::GetSystemFirmwareTable('RSMB', 0, nullptr, 0);
  if (buf_size <= 8) return;

  std::vector<BYTE> buffer(static_cast<size_t>(buf_size));
  const DWORD read_bytes =
      ::GetSystemFirmwareTable('RSMB', 0, buffer.data(), buf_size);
  if (read_bytes <= 8) return;

  // RawSMBIOSData header is 8 bytes; table follows immediately.
  size_t pos = 8;
  const size_t total = static_cast<size_t>(read_bytes);

  while (pos + 4 <= total) {
    const uint8_t type = buffer[pos];
    const uint8_t length = buffer[pos + 1];
    if (length < 4 || pos + length > total) {
      break;
    }

    if (type == 1 && length >= 24 && mb_uuid_out.empty()) {
      const BYTE* uuid = buffer.data() + pos + 8;
      bool all_zero = true;
      bool all_ff = true;
      for (size_t i = 0; i < 16; ++i) {
        if (uuid[i] != 0x00) all_zero = false;
        if (uuid[i] != 0xFF) all_ff = false;
      }
      if (!all_zero && !all_ff) {
        char formatted[40]{};
        std::snprintf(
            formatted, sizeof(formatted),
            "%02X%02X%02X%02X-%02X%02X-%02X%02X-%02X%02X-%02X%02X%02X%02X%02X%02X",
            uuid[3], uuid[2], uuid[1], uuid[0],
            uuid[5], uuid[4],
            uuid[7], uuid[6],
            uuid[8], uuid[9],
            uuid[10], uuid[11], uuid[12], uuid[13], uuid[14], uuid[15]);
        mb_uuid_out = formatted;
      }
    } else if (type == 2 && length >= 8 && board_serial_out.empty()) {
      const size_t strings_offset = pos + length;
      const std::string mfg =
          ReadSmbiosString(buffer, strings_offset, buffer[pos + 4]);
      const std::string product =
          ReadSmbiosString(buffer, strings_offset, buffer[pos + 5]);
      const std::string serial =
          ReadSmbiosString(buffer, strings_offset, buffer[pos + 7]);
      if (!IsPlaceholderValue(serial)) {
        board_serial_out = mfg + "|" + product + "|" + serial;
      }
    }

    // Advance past formatted area + double-null string terminator.
    size_t next = pos + length;
    while (next + 1 < total && !(buffer[next] == 0 && buffer[next + 1] == 0)) {
      ++next;
    }
    if (next + 1 >= total) {
      break;
    }
    pos = next + 2;
  }
}

std::string ReadCpuSignature() {
  int info[4] = {0, 0, 0, 0};
  __cpuid(info, 0);
  const int max_leaf = info[0];

  char vendor[13]{};
  std::memcpy(vendor + 0, &info[1], 4);
  std::memcpy(vendor + 4, &info[3], 4);
  std::memcpy(vendor + 8, &info[2], 4);
  vendor[12] = '\0';

  uint32_t sig = 0;
  uint32_t brand_features = 0;
  if (max_leaf >= 1) {
    int f1[4] = {0, 0, 0, 0};
    __cpuid(f1, 1);
    sig = static_cast<uint32_t>(f1[0]);
    // Mask out EBX[31:24] (initial APIC ID, which varies per core).
    brand_features = static_cast<uint32_t>(f1[1]) & 0x00FFFFFFu;
  }

  std::string brand;
  int ext_info[4] = {0, 0, 0, 0};
  __cpuid(ext_info, static_cast<int>(0x80000000u));
  const uint32_t max_ext = static_cast<uint32_t>(ext_info[0]);
  if (max_ext >= 0x80000004u) {
    char brand_buf[49]{};
    for (uint32_t i = 0; i < 3; ++i) {
      int regs[4] = {0, 0, 0, 0};
      __cpuid(regs, static_cast<int>(0x80000002u + i));
      std::memcpy(brand_buf + (i * 16), regs, 16);
    }
    brand_buf[48] = '\0';
    brand = TrimAscii(brand_buf);
  }

  char hex_sig[32]{};
  std::snprintf(hex_sig, sizeof(hex_sig), "%08X:%06X", sig, brand_features);
  return std::string(vendor) + "|" + hex_sig + "|" + brand;
}

std::string ReadPrimaryDiskSerial() {
  // dwDesiredAccess = 0 allows querying storage device descriptor without admin.
  HANDLE handle = ::CreateFileW(
      L"\\\\.\\PhysicalDrive0", 0, FILE_SHARE_READ | FILE_SHARE_WRITE,
      nullptr, OPEN_EXISTING, 0, nullptr);
  if (handle == INVALID_HANDLE_VALUE) {
    return std::string();
  }

  STORAGE_PROPERTY_QUERY query{};
  query.PropertyId = StorageDeviceProperty;
  query.QueryType = PropertyStandardQuery;

  std::vector<BYTE> out(4096, 0);
  DWORD bytes_returned = 0;
  const BOOL ok = ::DeviceIoControl(
      handle, IOCTL_STORAGE_QUERY_PROPERTY, &query, sizeof(query), out.data(),
      static_cast<DWORD>(out.size()), &bytes_returned, nullptr);
  ::CloseHandle(handle);

  if (!ok || bytes_returned < sizeof(STORAGE_DEVICE_DESCRIPTOR)) {
    return std::string();
  }

  const auto* desc =
      reinterpret_cast<const STORAGE_DEVICE_DESCRIPTOR*>(out.data());
  if (desc->SerialNumberOffset == 0 ||
      desc->SerialNumberOffset >= bytes_returned) {
    return std::string();
  }

  const size_t offset = static_cast<size_t>(desc->SerialNumberOffset);
  const size_t max_len = static_cast<size_t>(bytes_returned) - offset;
  const char* ptr = reinterpret_cast<const char*>(out.data() + offset);
  const size_t str_len = ::strnlen(ptr, max_len);
  const std::string serial = TrimAscii(std::string(ptr, str_len));
  return IsPlaceholderValue(serial) ? std::string() : serial;
}

std::string ReadWindowsMachineGuid() {
  wchar_t buf[256]{};
  DWORD buf_bytes = sizeof(buf);
  const LONG rc = ::RegGetValueW(
      HKEY_LOCAL_MACHINE, L"SOFTWARE\\Microsoft\\Cryptography", L"MachineGuid",
      RRF_RT_REG_SZ | RRF_SUBKEY_WOW6464KEY, nullptr, buf, &buf_bytes);
  if (rc != ERROR_SUCCESS) {
    return std::string();
  }
  return TrimAscii(WideToUtf8(std::wstring(buf)));
}

const std::string* GetStringArg(const flutter::EncodableMap& args,
                                const char* key) {
  const auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) return nullptr;
  return std::get_if<std::string>(&it->second);
}

}  // namespace

SecurityBridge::SecurityBridge(flutter::BinaryMessenger* messenger) {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, kChannelName, &flutter::StandardMethodCodec::GetInstance());

  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        HandleMethodCall(call, std::move(result));
      });
}

SecurityBridge::~SecurityBridge() = default;

void SecurityBridge::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = call.method_name();

  if (method == "getHardwareSignals") {
    std::string mb_uuid;
    std::string board_serial;
    ReadSmbiosIdentifiers(mb_uuid, board_serial);
    const std::string cpu_id = ReadCpuSignature();
    const std::string disk_serial = ReadPrimaryDiskSerial();
    const std::string win_guid = ReadWindowsMachineGuid();

    flutter::EncodableMap map;
    map[flutter::EncodableValue("mb_uuid")] = flutter::EncodableValue(mb_uuid);
    map[flutter::EncodableValue("board_serial")] =
        flutter::EncodableValue(board_serial);
    map[flutter::EncodableValue("cpu_id")] = flutter::EncodableValue(cpu_id);
    map[flutter::EncodableValue("disk_serial")] =
        flutter::EncodableValue(disk_serial);
    map[flutter::EncodableValue("win_guid")] =
        flutter::EncodableValue(win_guid);
    result->Success(flutter::EncodableValue(map));
    return;
  }

  if (method == "dpapiProtect") {
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
    if (!args) {
      result->Error("INVALID_ARGS", "Expected map arguments");
      return;
    }
    const std::string* data_b64 = GetStringArg(*args, "data");
    const std::string* entropy_b64 = GetStringArg(*args, "entropy");
    if (!data_b64) {
      result->Error("INVALID_ARGS", "Missing data");
      return;
    }

    std::vector<BYTE> plain;
    std::vector<BYTE> entropy;
    if (!Base64ToBytes(*data_b64, plain) ||
        (entropy_b64 && !Base64ToBytes(*entropy_b64, entropy))) {
      result->Error("INVALID_BASE64", "Failed to decode base64 input");
      return;
    }

    DATA_BLOB in_blob{static_cast<DWORD>(plain.size()),
                      plain.empty() ? nullptr : plain.data()};
    DATA_BLOB entropy_blob{static_cast<DWORD>(entropy.size()),
                           entropy.empty() ? nullptr : entropy.data()};
    DATA_BLOB out_blob{};

    const BOOL ok = ::CryptProtectData(
        &in_blob, L"SClinicVault", entropy.empty() ? nullptr : &entropy_blob,
        nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN, &out_blob);

    // Zero sensitive plaintext buffer.
    if (!plain.empty()) {
      ::SecureZeroMemory(plain.data(), plain.size());
    }

    if (!ok) {
      result->Error("DPAPI_PROTECT_FAILED", "CryptProtectData failed");
      return;
    }

    std::vector<BYTE> cipher(
        out_blob.pbData, out_blob.pbData + static_cast<size_t>(out_blob.cbData));
    ::LocalFree(out_blob.pbData);

    result->Success(flutter::EncodableValue(BytesToBase64(cipher)));
    return;
  }

  if (method == "dpapiUnprotect") {
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
    if (!args) {
      result->Error("INVALID_ARGS", "Expected map arguments");
      return;
    }
    const std::string* data_b64 = GetStringArg(*args, "data");
    const std::string* entropy_b64 = GetStringArg(*args, "entropy");
    if (!data_b64) {
      result->Error("INVALID_ARGS", "Missing data");
      return;
    }

    std::vector<BYTE> cipher;
    std::vector<BYTE> entropy;
    if (!Base64ToBytes(*data_b64, cipher) ||
        (entropy_b64 && !Base64ToBytes(*entropy_b64, entropy))) {
      result->Error("INVALID_BASE64", "Failed to decode base64 input");
      return;
    }

    DATA_BLOB in_blob{static_cast<DWORD>(cipher.size()),
                      cipher.empty() ? nullptr : cipher.data()};
    DATA_BLOB entropy_blob{static_cast<DWORD>(entropy.size()),
                           entropy.empty() ? nullptr : entropy.data()};
    DATA_BLOB out_blob{};

    const BOOL ok = ::CryptUnprotectData(
        &in_blob, nullptr, entropy.empty() ? nullptr : &entropy_blob, nullptr,
        nullptr, CRYPTPROTECT_UI_FORBIDDEN, &out_blob);
    if (!ok) {
      result->Error("DPAPI_FAILED", "CryptUnprotectData failed");
      return;
    }

    std::vector<BYTE> plain(
        out_blob.pbData, out_blob.pbData + static_cast<size_t>(out_blob.cbData));
    ::SecureZeroMemory(out_blob.pbData, out_blob.cbData);
    ::LocalFree(out_blob.pbData);

    const std::string out_b64 = BytesToBase64(plain);
    if (!plain.empty()) {
      ::SecureZeroMemory(plain.data(), plain.size());
    }
    result->Success(flutter::EncodableValue(out_b64));
    return;
  }

  if (method == "writeRegistryAnchor") {
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
    if (!args) {
      result->Error("INVALID_ARGS", "Expected map arguments");
      return;
    }
    const std::string* value_name = GetStringArg(*args, "valueName");
    const std::string* value = GetStringArg(*args, "value");
    if (!value_name || !value) {
      result->Error("INVALID_ARGS", "Missing valueName or value");
      return;
    }

    HKEY hkey = nullptr;
    const LONG open_rc = ::RegCreateKeyExW(
        HKEY_CURRENT_USER, kRegistryAnchorSubkey, 0, nullptr,
        REG_OPTION_NON_VOLATILE, KEY_SET_VALUE, nullptr, &hkey, nullptr);
    if (open_rc != ERROR_SUCCESS) {
      result->Error("REGISTRY_ERROR", "Unable to open HKCU anchor key");
      return;
    }

    const std::wstring w_name = Utf8ToWide(*value_name);
    const std::wstring w_val = Utf8ToWide(*value);
    const DWORD byte_len = static_cast<DWORD>((w_val.size() + 1) * sizeof(wchar_t));
    const LONG set_rc = ::RegSetValueExW(
        hkey, w_name.c_str(), 0, REG_SZ,
        reinterpret_cast<const BYTE*>(w_val.c_str()), byte_len);
    ::RegCloseKey(hkey);

    if (set_rc != ERROR_SUCCESS) {
      result->Error("REGISTRY_ERROR", "Unable to write HKCU anchor value");
      return;
    }
    result->Success(flutter::EncodableValue(true));
    return;
  }

  if (method == "readRegistryAnchor") {
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
    if (!args) {
      result->Error("INVALID_ARGS", "Expected map arguments");
      return;
    }
    const std::string* value_name = GetStringArg(*args, "valueName");
    if (!value_name) {
      result->Error("INVALID_ARGS", "Missing valueName");
      return;
    }

    const std::wstring w_name = Utf8ToWide(*value_name);
    DWORD byte_len = 0;
    const LONG size_rc = ::RegGetValueW(
        HKEY_CURRENT_USER, kRegistryAnchorSubkey, w_name.c_str(), RRF_RT_REG_SZ,
        nullptr, nullptr, &byte_len);
    if (size_rc != ERROR_SUCCESS || byte_len == 0) {
      result->Success(flutter::EncodableValue());
      return;
    }

    std::wstring w_val(static_cast<size_t>(byte_len / sizeof(wchar_t)), L'\0');
    const LONG read_rc = ::RegGetValueW(
        HKEY_CURRENT_USER, kRegistryAnchorSubkey, w_name.c_str(), RRF_RT_REG_SZ,
        nullptr, w_val.data(), &byte_len);
    if (read_rc != ERROR_SUCCESS) {
      result->Success(flutter::EncodableValue());
      return;
    }
    while (!w_val.empty() && w_val.back() == L'\0') {
      w_val.pop_back();
    }
    result->Success(flutter::EncodableValue(WideToUtf8(w_val)));
    return;
  }

  if (method == "checkRuntimeIntegrity") {
    BOOL remote_debugger = FALSE;
    ::CheckRemoteDebuggerPresent(::GetCurrentProcess(), &remote_debugger);
    flutter::EncodableMap map;
    map[flutter::EncodableValue("debugger_present")] =
        flutter::EncodableValue(::IsDebuggerPresent() != FALSE);
    map[flutter::EncodableValue("remote_debugger")] =
        flutter::EncodableValue(remote_debugger != FALSE);
    result->Success(flutter::EncodableValue(map));
    return;
  }

  if (method == "pickLicenseFile") {
    wchar_t file_buf[4096] = {0};
    OPENFILENAMEW ofn{};
    ofn.lStructSize = sizeof(ofn);
    ofn.hwndOwner = ::GetActiveWindow();
    ofn.lpstrFile = file_buf;
    ofn.nMaxFile = static_cast<DWORD>(sizeof(file_buf) / sizeof(wchar_t));
    ofn.lpstrFilter =
        L"License Files (*.lic;*.txt)\0*.lic;*.txt\0All Files (*.*)\0*.*\0\0";
    ofn.nFilterIndex = 1;
    ofn.lpstrTitle = L"Select SClinic License File (.lic)";
    ofn.Flags = OFN_PATHMUSTEXIST | OFN_FILEMUSTEXIST | OFN_NOCHANGEDIR;

    if (::GetOpenFileNameW(&ofn)) {
      result->Success(flutter::EncodableValue(WideToUtf8(std::wstring(file_buf))));
    } else {
      result->Success(flutter::EncodableValue());
    }
    return;
  }

  result->NotImplemented();
}

