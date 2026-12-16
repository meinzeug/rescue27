import 'dart:async';

import 'package:app/preparedness/pantry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
// The fake only uses the interface installed with webview_flutter.
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

class _Platform extends WebViewPlatform {
  final controllers = <_Controller>[];
  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) {
    final controller = _Controller(params);
    controllers.add(controller);
    return controller;
  }

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => _Delegate(params);
  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
    PlatformWebViewWidgetCreationParams params,
  ) => _Widget(params);
}

class _Delegate extends PlatformNavigationDelegate {
  _Delegate(super.params) : super.implementation();
  late PageEventCallback finish;
  @override
  Future<void> setOnPageFinished(PageEventCallback callback) async =>
      finish = callback;
  @override
  Future<void> setOnNavigationRequest(
    NavigationRequestCallback callback,
  ) async {}
  @override
  Future<void> setOnWebResourceError(WebResourceErrorCallback callback) async {}
}

class _Widget extends PlatformWebViewWidget {
  _Widget(super.params) : super.implementation();
  @override
  Widget build(BuildContext context) => const Text('Offlineansicht');
}

class _Controller extends PlatformWebViewController {
  _Controller(super.params) : super.implementation();
  final calls = <String>[];
  late _Delegate delegate;
  bool draft = false;
  @override
  Future<void> setBackgroundColor(Color color) async {}
  @override
  Future<void> setJavaScriptMode(JavaScriptMode mode) async {}
  @override
  Future<void> addJavaScriptChannel(JavaScriptChannelParams params) async {}
  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate handler,
  ) async => delegate = handler as _Delegate;
  @override
  Future<void> loadFlutterAsset(String key) async =>
      delegate.finish('file:///android_asset/flutter_assets/$key');
  @override
  Future<Object> runJavaScriptReturningResult(String javaScript) async {
    calls.add(javaScript);
    if (javaScript == 'window.pantryHasDraft()') return draft;
    if (javaScript.startsWith('window.jumpPantry(')) return !draft;
    return true;
  }
}

void main() {
  testWidgets(
    'one WebView per profile, safe jump, covered route and discard guard',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      final platform = _Platform();
      WebViewPlatform.instance = platform;
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: Text('Start'))),
      );
      final context = tester.element(find.text('Start'));
      const profile = 'jump-private';
      expect(await jumpInPantry(profile, 'home'), isFalse);
      unawaited(showPantry(context, profile, page: 'week3'));
      unawaited(showPantry(context, profile, page: 'water'));
      expect(isPantryOpen(profile), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('Offlineansicht'), findsOneWidget);
      final web = platform.controllers.single;
      expect(web.calls.single, contains('startPantry(null,"week3")'));
      expect(await jumpInPantry('unrelated', 'food'), isFalse);
      expect(await jumpInPantry(profile, 'food'), isTrue);
      expect(web.calls.last, 'window.jumpPantry("food")');
      await showPantry(context, profile, page: 'bbk');
      expect(web.calls.last, 'window.jumpPantry("bbk")');
      expect(platform.controllers, hasLength(1));

      web.draft = true;
      final cancelled = closeActivePantry(profile);
      await tester.pumpAndSettle();
      expect(find.text('Bleiben'), findsOneWidget);
      final count = web.calls.length;
      expect(await jumpInPantry(profile, 'calendar'), isTrue);
      expect(await closeActivePantry(profile), isFalse);
      expect(web.calls.length, count);
      await tester.tap(find.text('Bleiben'));
      await tester.pumpAndSettle();
      expect(await cancelled, isFalse);
      expect(isPantryOpen(profile), isTrue);
      web.draft = false;
      expect(await closeActivePantry(profile), isTrue);
      await tester.pumpAndSettle();
      expect(isPantryOpen(profile), isFalse);
      expect(await jumpInPantry(profile, 'stock'), isFalse);
      expect(find.text('Start'), findsOneWidget);
    },
  );
}
