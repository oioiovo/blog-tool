import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:url_launcher/url_launcher.dart';

class GitHubAccount {
  GitHubAccount({
    FlutterSecureStorage? vault,
    Future<String> Function(String)? validate,
  }) : _vault =
           vault ??
           const FlutterSecureStorage(
             mOptions: MacOsOptions(usesDataProtectionKeychain: false),
           ),
       _validate = validate ?? _verify;

  final FlutterSecureStorage _vault;
  final Future<String> Function(String) _validate;
  static const _key = 'com.oioiovo.blogAdmin.github.blog';
  String? _token;
  String? get token => _token;
  String? login;
  String? notice;

  Future<void> restore() async {
    try {
      final saved = await _vault.read(key: _key);
      if (saved == null) return;
      final map = jsonDecode(saved) as Map;
      final name = map['login'] as String;
      final secret = map['token'] as String;
      if (name.isNotEmpty && secret.isNotEmpty) {
        login = name;
        _token = secret;
      }
    } catch (_) {
      notice = '无法读取系统凭据，仍可匿名同步和本地编辑。';
    }
  }

  static Future<String> _verify(String value) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    Future<Map> get(String path) async {
      final request = await client.getUrl(Uri.https('api.github.com', path));
      request.followRedirects = false;
      request.headers.set('Authorization', 'Bearer $value');
      request.headers.set('Accept', 'application/vnd.github+json');
      request.headers.set('User-Agent', 'oioiovo-blog-tool');
      final response = await request.close();
      if (response.statusCode == 401) {
        throw const FormatException('令牌无效或已过期，请重新创建。');
      }
      if (response.statusCode != 200) {
        throw FormatException('无法验证仓库访问权限（HTTP ${response.statusCode}）。');
      }
      return jsonDecode(await utf8.decoder.bind(response).join()) as Map;
    }

    try {
      final profile = await get('/user').timeout(const Duration(seconds: 20));
      final repo = await get(
        '/repos/oioiovo/blog',
      ).timeout(const Duration(seconds: 20));
      if (repo['permissions']?['push'] != true) {
        throw const FormatException('当前 GitHub 账号没有该仓库的推送权限。');
      }
      return profile['login'] as String;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> connect(String input) async {
    final value = input.trim();
    if (!RegExp(r'^github_pat_[a-zA-Z0-9_]+$').hasMatch(value)) {
      throw const FormatException('请输入 GitHub 细粒度个人访问令牌。');
    }
    final name = await _validate(value);
    final json = jsonEncode({'login': name, 'token': value});
    await _vault.write(key: _key, value: json);
    if (await _vault.read(key: _key) != json) throw StateError('保存失败');
    login = name;
    _token = value;
    notice = null;
  }

  Future<void> disconnect() async {
    await _vault.delete(key: _key);
    _token = null;
    login = null;
    notice = null;
  }
}

class GitHubDialog extends StatefulWidget {
  const GitHubDialog({super.key, required this.account});
  final GitHubAccount account;
  @override
  State<GitHubDialog> createState() => _GitHubDialogState();
}

class _GitHubDialogState extends State<GitHubDialog> {
  final _input = TextEditingController();
  bool _busy = false;
  String? _error;
  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _submit(bool logout) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (logout) {
        await widget.account.disconnect();
      } else {
        await widget.account.connect(_input.text);
      }
      if (mounted) Navigator.pop(context);
    } on FormatException catch (e) {
      _error = e.message;
    } on IOException {
      _error = '无法连接 GitHub，请检查网络后重试。';
    } on TimeoutException {
      _error = 'GitHub 验证超时，请重试。';
    } catch (_) {
      _error = '无法完成授权，请检查系统安全存储是否可用。';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.account.login;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        scrollable: true,
        title: Text(user == null ? '连接 GitHub' : 'GitHub · @$user'),
        content: SizedBox(
          width: 460,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('浏览和本地保存无需登录。上传草稿与发布需要推送权限。'),
              const SizedBox(height: 14),
              const Text(
                '创建细粒度令牌时，仅选择 oioiovo/blog，设置 Contents 为 Read and write。',
              ),
              TextButton.icon(
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('在 GitHub 创建令牌'),
                onPressed: _busy
                    ? null
                    : () async {
                        final uri = Uri.https(
                          'github.com',
                          '/settings/personal-access-tokens/new',
                          {
                            'name': 'Blog Admin',
                            'target_name': 'oioiovo',
                            'contents': 'write',
                          },
                        );
                        try {
                          if (await launchUrl(
                            uri,
                            mode: LaunchMode.externalApplication,
                          )) {
                            return;
                          }
                        } catch (_) {}
                        if (mounted) {
                          setState(
                            () => _error =
                                '请在浏览器打开 https://github.com/settings/personal-access-tokens/new',
                          );
                        }
                      },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _input,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                enabled: !_busy,
                decoration: InputDecoration(
                  labelText: user == null ? '细粒度访问令牌' : '替换令牌',
                  hintText: 'github_pat_…',
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                '凭据保存在系统安全存储中。断开连接仅清除本机凭据。',
                style: TextStyle(fontSize: 12),
              ),
              if (_error != null || widget.account.notice != null)
                SelectableText(
                  _error ?? widget.account.notice!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (_busy) const LinearProgressIndicator(),
            ],
          ),
        ),
        actions: [
          if (user != null)
            TextButton(
              onPressed: _busy ? null : () => _submit(true),
              child: const Text('断开连接'),
            ),
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
          FilledButton(
            onPressed: _busy ? null : () => _submit(false),
            child: const Text('验证并保存'),
          ),
        ],
      ),
    );
  }
}
