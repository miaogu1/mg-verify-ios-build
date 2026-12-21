import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/network/api_client.dart';
import '../core/storage/storage.dart';
import '../providers/auth_provider.dart';

/// Avatar is a private binary endpoint, not a field returned by account details.
class UserAvatar extends StatefulWidget {
  @visibleForTesting
  static Dio Function()? transportFactory;
  final double size;
  const UserAvatar({super.key, this.size = 64});
  @override
  State<UserAvatar> createState() => _UserAvatarState();
}

class _UserAvatarState extends State<UserAvatar> {
  String? _identity;
  Future<Uint8List?>? _bytes;
  Dio? _dio;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = context.watch<AuthProvider>();
    final identity =
        '${auth.token}:${auth.avatarRevision}:${Storage.getSavedIsAgent()}';
    if (_identity == identity) return;
    _identity = identity;
    _dio?.close(force: true);
    _dio = UserAvatar.transportFactory?.call() ??
        Dio(BaseOptions(
            connectTimeout: const Duration(seconds: 10),
            receiveTimeout: const Duration(seconds: 15)));
    _bytes = _load(auth.token);
  }

  Future<Uint8List?> _load(String token) async {
    if (token.isEmpty || Storage.getSavedIsAgent()) return null;
    try {
      final response = await _dio!.get<List<int>>(
          '${ApiClient.instance.baseUrl}/center/avatar',
          options: Options(
              responseType: ResponseType.bytes,
              followRedirects: false,
              headers: {
                'DEV-Authorization':
                    token.startsWith('Bearer ') ? token : 'Bearer $token',
                'Cache-Control': 'no-cache'
              }));
      if (!(response.headers.value('content-type') ?? '').startsWith('image/'))
        return null;
      return Uint8List.fromList(response.data!);
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _dio?.close(force: true);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
      width: widget.size,
      height: widget.size,
      child: FutureBuilder<Uint8List?>(
          future: _bytes,
          builder: (context, snapshot) {
            final placeholder = Center(
                child: Icon(Icons.person,
                    color: Colors.white, size: widget.size / 2));
            if (snapshot.connectionState != ConnectionState.done ||
                snapshot.data == null) return placeholder;
            return Image.memory(snapshot.data!,
                fit: BoxFit.cover, errorBuilder: (_, __, ___) => placeholder);
          }));
}
