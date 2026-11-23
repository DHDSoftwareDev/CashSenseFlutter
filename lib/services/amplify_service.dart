import 'dart:async';
// ignore_for_file: await_only_futures, unused_import, unnecessary_import

import 'dart:convert';
import 'cognito_service.dart';
import 'dart:io';

import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:amplify_api/amplify_api.dart';
import 'package:amplify_storage_s3/amplify_storage_s3.dart';
import 'package:flutter/foundation.dart';

/// Lightweight wrapper around common Amplify operations used by the app.
class AmplifyService {
  /// Sign in with username (email) and password.
  /// Returns true when signed in successfully.
  static Future<bool> signIn(String username, String password) async {
    try {
      final result = await CognitoService.signIn(email: username, password: password);
      return result.isSignedIn;
    } on AuthException catch (e) {
      debugPrint('Amplify signIn error: ${e.message}');
      return false;
    }
  }

  /// Returns the current authenticated user, or null when not signed in.
  static Future<AuthUser?> getCurrentUser() async {
    try {
      return await Amplify.Auth.getCurrentUser();
    } on AuthException catch (_) {
      return null;
    }
  }

  /// Sign out the current user.
  static Future<void> signOut() async {
    try {
      await CognitoService.signOut();
    } on AuthException catch (e) {
      debugPrint('Amplify signOut error: ${e.message}');
    }
  }

  /// Perform a REST GET request using Amplify.API.
  /// Returns the raw response (may be a typed response depending on Amplify version).
  static Future<dynamic> apiGet(String path, {Map<String, String>? queryParameters}) async {
    try {
      final operation = Amplify.API.get(path, queryParameters: queryParameters);
      final response = await operation.response;
      return response;
    } on ApiException catch (e) {
      debugPrint('Amplify API GET error: ${e.message}');
      rethrow;
    }
  }

  static const _transferTimeout = Duration(seconds: 60);

  /// Upload failures must reach the UI; they are never reported as absence.
  static Future<bool> uploadFile(String filePath, String key) async {
    if (!await File(filePath).exists()) {
      throw const FileSystemException('The local backup file is missing.');
    }
    final operation = Amplify.Storage.uploadFile(
      localFile: AWSFile.fromPath(filePath),
      path: StoragePath.fromString(key),
    );
    try {
      await operation.result.timeout(_transferTimeout);
      return true;
    } on TimeoutException {
      unawaited(operation.cancel().catchError((Object e) {
        debugPrint('Backup upload cancellation failed: $e');
      }));
      throw TimeoutException('Cloud upload timed out. Check your connection and try again.');
    }
  }

  /// False means S3 explicitly returned not-found. Other errors remain errors.
  static Future<bool> downloadFile(String key, String downloadPath) async {
    final operation = Amplify.Storage.downloadFile(
      path: StoragePath.fromString(key),
      localFile: AWSFile.fromPath(downloadPath),
    );
    try {
      await operation.result.timeout(_transferTimeout);
      if (!await File(downloadPath).exists()) {
        throw const FileSystemException('The download completed without a backup file.');
      }
      return true;
    } on StorageNotFoundException {
      return false;
    } on TimeoutException {
      unawaited(operation.cancel().catchError((Object e) {
        debugPrint('Backup download cancellation failed: $e');
      }));
      throw TimeoutException('Cloud download timed out. Check your connection and try again.');
    }
  }
}
