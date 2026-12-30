import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';

import 'api.dart';

/// Lets a message show a SnackBar while the app is open.
final messengerKey = GlobalKey<ScaffoldMessengerState>();

/// The proposal whose chat is on screen, which already shows new messages.
String? openChat;

/// Saves this phone's token for whoever is signed in.
Future<void> startNotifications(Api api) async {
  try {
    await Firebase.initializeApp();
    final messaging = FirebaseMessaging.instance;
    await messaging.requestPermission();

    Future<void> save(String? token) async {
      if (token == null || api.user == null) return;
      try {
        await api.call('POST', '/device-tokens', body: {'token': token});
      } catch (error) {
        debugPrint('Could not save the notification token: $error');
      }
    }

    // Profile changes also arrive here, and need no new token.
    api.users.map((user) => user?.id).distinct().listen((id) async {
      if (id != null) await save(await messaging.getToken());
    });
    messaging.onTokenRefresh.listen(save);

    // Android shows nothing by itself while the app is open.
    FirebaseMessaging.onMessage.listen((message) {
      final body = message.notification?.body;
      final shown =
          openChat != null && message.data['proposal_id'] == openChat;
      if (body != null && !shown) {
        messengerKey.currentState?.showSnackBar(SnackBar(content: Text(body)));
      }
    });

    // Last, because it fails offline and must not stop the listeners above.
    if (api.user != null) await save(await messaging.getToken());
  } catch (error) {
    // The app still works where Firebase is not set up.
    debugPrint('Notifications are off: $error');
  }
}

/// Call before signing out, so this phone stops getting the account's messages.
Future<void> stopNotifications(Api api) async {
  if (Firebase.apps.isEmpty) return;
  try {
    final token = await FirebaseMessaging.instance.getToken();
    if (token == null) return;
    await api.call('DELETE', '/device-tokens',
        body: {'token': token}, timeout: const Duration(seconds: 5));
  } catch (error) {
    debugPrint('Could not remove the notification token: $error');
  }
}
