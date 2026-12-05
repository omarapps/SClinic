#ifndef RUNNER_SECURITY_BRIDGE_H_
#define RUNNER_SECURITY_BRIDGE_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <memory>

// Exposes Win32 hardware identity, DPAPI protection, registry anchors,
// and basic runtime integrity checks to Dart via MethodChannel.
class SecurityBridge {
 public:
  explicit SecurityBridge(flutter::BinaryMessenger* messenger);
  ~SecurityBridge();

  SecurityBridge(const SecurityBridge&) = delete;
  SecurityBridge& operator=(const SecurityBridge&) = delete;

 private:
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

#endif  // RUNNER_SECURITY_BRIDGE_H_
