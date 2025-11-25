#include "include/flutter_llama_cpp/flutter_llama_cpp_plugin_c_api.h"

#include <flutter/plugin_registrar_windows.h>

#include "flutter_llama_cpp_plugin.h"

void FlutterLlamaCppPluginCApiRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  flutter_llama_cpp::FlutterLlamaCppPlugin::RegisterWithRegistrar(
      flutter::PluginRegistrarManager::GetInstance()
          ->GetRegistrar<flutter::PluginRegistrarWindows>(registrar));
}
