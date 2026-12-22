#include "simple_secure_storage_windows_plugin.h"

#include <flutter/standard_method_codec.h>

#include <filesystem>

#include "utilities.h"

using namespace flutter;
namespace fs = std::filesystem;

namespace simple_secure_storage {

  namespace {
    // Windows credentials are shared by applications running as the same user.
    std::optional<std::string> defaultNamespace() {
      std::wstring path(32768, L'\0');
      const auto length = GetModuleFileNameW(nullptr, path.data(), static_cast<DWORD>(path.size()));
      if (length == 0 || length >= path.size()) {
        return std::nullopt;
      }
      path.resize(length);
      return "fr.skyost.simple_secure_storage." + toUtf8(fs::path(path).filename().wstring());
    }
  }  // namespace

  // static
  void SimpleSecureStorageWindowsPlugin::RegisterWithRegistrar(
    flutter::PluginRegistrarWindows *registrar
  ) {
    auto channel =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
        registrar->messenger(), "fr.skyost.simple_secure_storage", &flutter::StandardMethodCodec::GetInstance()
      );

    auto plugin = std::make_unique<SimpleSecureStorageWindowsPlugin>();

    channel->SetMethodCallHandler(
      [plugin_pointer = plugin.get()](const auto &call, auto result) {
        plugin_pointer->HandleMethodCall(call, std::move(result));
      }
    );

    registrar->AddPlugin(std::move(plugin));
  }

  SimpleSecureStorageWindowsPlugin::SimpleSecureStorageWindowsPlugin() {}

  SimpleSecureStorageWindowsPlugin::~SimpleSecureStorageWindowsPlugin() {}

  void SimpleSecureStorageWindowsPlugin::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue> &methodCall,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result
  ) {
    const auto &method = methodCall.method_name();
    const auto *arguments = std::get_if<EncodableMap>(methodCall.arguments());
    if (method == "initialize") {
      if (!arguments) {
        result->Error("invalid_arguments", "Expected an initialization options map.");
        return;
      }
      const auto it = arguments->find(EncodableValue("namespace"));
      if (it == arguments->end() || it->second.IsNull()) {
        auto fallback = defaultNamespace();
        if (!fallback) {
          result->Error("initialization_error", "Could not determine the executable name. Please provide a namespace.");
          return;
        }
        initialize(*fallback);
      } else if (const auto *name = std::get_if<std::string>(&it->second)) {
        initialize(*name);
      } else {
        result->Error("invalid_arguments", "Expected a string namespace.");
        return;
      }
      result->Success(EncodableValue(true));
      return;
    }

    if (method != "has" && method != "read" && method != "write" && method != "delete" &&
        method != "list" && method != "clear") {
      result->NotImplemented();
      return;
    }
    if (!ensureInitialized(result)) {
      return;
    }

    if (method == "list") {
      auto map = list();
      auto encodableMap = EncodableMap{};
      for (auto &[key, value] : map) {
        encodableMap.insert({EncodableValue(std::string(key)), EncodableValue(std::string(value))});
      }
      result->Success(EncodableValue(encodableMap));
      return;
    }
    if (method == "clear") {
      auto callResult = clear();
      if (std::get<0>(callResult) == 0) {
        result->Success(EncodableValue(true));
      } else {
        result->Error("clear_error", std::get<1>(callResult), std::get<0>(callResult));
      }
      return;
    }

    const auto stringArgument = [arguments](const char *name) -> const std::string * {
      if (!arguments) {
        return nullptr;
      }
      const auto it = arguments->find(EncodableValue(name));
      return it == arguments->end() ? nullptr : std::get_if<std::string>(&it->second);
    };
    const auto *key = stringArgument("key");
    if (!key) {
      result->Error("invalid_arguments", "Expected a string key.");
      return;
    }

    if (method == "has") {
      result->Success(EncodableValue(has(*key)));
    } else if (method == "read") {
      auto value = read(*key);
      result->Success(value ? EncodableValue(*value) : EncodableValue());
    } else if (method == "write") {
      const auto *value = stringArgument("value");
      if (!value) {
        result->Error("invalid_arguments", "Expected a string value.");
        return;
      }
      auto callResult = write(*key, *value);
      if (std::get<0>(callResult) == 0) {
        result->Success(EncodableValue(true));
      } else {
        result->Error("write_error", std::get<1>(callResult), std::get<0>(callResult));
      }
    } else if (method == "delete") {
      auto callResult = remove(*key);
      if (std::get<0>(callResult) == 0) {
        result->Success(EncodableValue(true));
      } else {
        result->Error("delete_error", std::get<1>(callResult), std::get<0>(callResult));
      }
    }
  }

  // Initializes the plugin .
  void SimpleSecureStorageWindowsPlugin::initialize(std::string _appNamespace) {
    this->appNamespace = _appNamespace;
  }

  // Check if a key exists in the secure storage.
  bool SimpleSecureStorageWindowsPlugin::has(const std::string &key) {
    return read(key).has_value();
  }

  // Retrieve the value associated with a key from the secure storage.
  std::optional<std::string> SimpleSecureStorageWindowsPlugin::read(const std::string &key) {
    std::wstring targetName = getTargetName(key);
    PCREDENTIAL credential;
    BOOL result = CredRead(targetName.c_str(), CRED_TYPE_GENERIC, 0, &credential);
    if (!result) {
      auto test = getReturnTuple(result);
      return std::optional<std::string>();
    }
    std::string value = std::string((char*)credential->CredentialBlob);
    CredFree(credential);
    return value;
  }

  // Lists all key / value pairs.
  std::map<std::string, std::string> SimpleSecureStorageWindowsPlugin::list() {
    std::wstring targetName = getTargetName("*");
    DWORD count;
    PCREDENTIAL *credentials;
    BOOL result = CredEnumerate(targetName.c_str(), 0, &count, &credentials);
    std::map<std::string, std::string> map = std::map<std::string, std::string>();
    if (!result) {
      return map;
    }
    for (DWORD i = 0; i < count; ++i) {
      auto credential = credentials[i];
      std::string key = toUtf8(credential->UserName);
      std::string value = std::string((char *)credential->CredentialBlob);
      map[key] = value;
    }
    CredFree(credentials);
    return map;
  }

  // Store a key-value pair in the secure storage.
  std::tuple<int, std::string> SimpleSecureStorageWindowsPlugin::write(
    const std::string &key, const std::string &value
  ) {
    auto targetName = getTargetName(key);
    auto userName = toUtf16(key);

    auto credentialValue = value.c_str();

    CREDENTIAL credential = {};
    credential.Flags = 0;
    credential.Type = CRED_TYPE_GENERIC;
    credential.TargetName = (LPWSTR)targetName.c_str();
    credential.UserName = (LPWSTR)userName.c_str();
    credential.CredentialBlobSize = (DWORD)(1 + strlen(credentialValue));
    credential.CredentialBlob = (LPBYTE)credentialValue;
    credential.Persist = CRED_PERSIST_LOCAL_MACHINE;

    BOOL result = CredWrite(&credential, 0);
    return getReturnTuple(result);
  }

  // Remove a key-value pair from the secure storage.
  std::tuple<int, std::string> SimpleSecureStorageWindowsPlugin::remove(
    const std::string &key
  ) {
    std::wstring targetName = getTargetName(key);
    BOOL result = CredDelete(targetName.c_str(), CRED_TYPE_GENERIC, 0);
    return getReturnTuple(result);
  }

  // Clear all data from the secure storage.
  std::tuple<int, std::string> SimpleSecureStorageWindowsPlugin::clear() {
    std::wstring targetName = getTargetName("*");
    DWORD count;
    PCREDENTIAL *credentials;
    BOOL result = CredEnumerate(targetName.c_str(), 0, &count, &credentials);
    if (!result) {
      return getReturnTuple(result);
    }
    for (DWORD i = 0; i < count; ++i) {
      auto credential = credentials[i];
      result = CredDelete(credential->TargetName, credential->Type, 0);
      if (!result) {
        return getReturnTuple(result);
      }
    }
    CredFree(credentials);
    return getReturnTuple(result);
  }

  // Returns the target name associated with the specified key.
  std::wstring SimpleSecureStorageWindowsPlugin::getTargetName(const std::string &key) {
    return toUtf16(appNamespace.value() + "_" + key);
  }

  // Allows to unify the return object between methods.
  std::tuple<int, std::string> SimpleSecureStorageWindowsPlugin::getReturnTuple(bool result) {
    if (result) {
      return std::tuple<int, std::string>(0, "Success.");
    } else {
      DWORD error = GetLastError();
      if (error == ERROR_NOT_FOUND) {
        return std::tuple<int, std::string>(0, "Operation done with success since the specified key has not been found.");
      }
      LPWSTR errorMessageBuffer = nullptr;
      FormatMessage(FORMAT_MESSAGE_ALLOCATE_BUFFER | FORMAT_MESSAGE_FROM_SYSTEM | FORMAT_MESSAGE_IGNORE_INSERTS, nullptr, error, MAKELANGID(LANG_NEUTRAL, SUBLANG_DEFAULT), (LPWSTR)&errorMessageBuffer, 0, nullptr);
      if (errorMessageBuffer != nullptr) {
        std::string errorMessage = toUtf8(std::wstring(errorMessageBuffer));
        LocalFree(errorMessageBuffer);
        return std::tuple<int, std::string>(error, errorMessage);
      }
      return std::tuple<int, std::string>(error, "An error occured.");
    }
  }

  // Ensures the plugin has been initialized.
  bool SimpleSecureStorageWindowsPlugin::ensureInitialized(std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> & result) {
    if (!appNamespace.has_value()) {
      result->Error("namespace_is_null", "Please make sure you have initialized the plugin.");
      return false;
    }
    return true;
  }

}  // namespace simple_secure_storage
