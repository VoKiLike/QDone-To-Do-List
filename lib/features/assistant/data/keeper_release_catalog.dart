import 'package:flutter/services.dart';

/// Local build metadata. Flutter cannot pass a user-controlled URL to Android.
class KeeperReleaseCatalog {
  const KeeperReleaseCatalog();
  static const channel = MethodChannel('qdone/about');
  Future<Map<String, String>> read() async {
    try {
      return await channel.invokeMapMethod<String, String>('keeperSources') ??
          {};
    } on MissingPluginException {
      return {};
    } on PlatformException {
      return {};
    }
  }

  Future<bool> open(String source) async {
    try {
      return await channel.invokeMethod<bool>('openKeeperSource', source) ==
          true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
