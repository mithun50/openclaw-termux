import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openclaw/constants.dart';
import 'package:openclaw/models/ai_provider.dart';
import 'package:openclaw/services/provider_config_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(AppConstants.channelName);
  late Map<String, dynamic> original;
  late Map<String, dynamic>? written;
  late bool useProot;
  late int directWrites;
  late int prootWrites;

  setUp(() {
    original = {
      'models': {
        'providers': {
          'custom': {
            'baseUrl': 'http://localhost:1234/v1',
            'models': [
              {
                'id': 'custom-model',
                'input': ['text', 'image'],
              },
            ],
          },
        },
      },
      'agents': {
        'defaults': {
          'model': {
            'primary': 'previous-model',
            'fallbacks': ['backup-model'],
          },
        },
      },
      'gateway': {'mode': 'remote', 'port': 19000},
    };
    written = null;
    useProot = false;
    directWrites = 0;
    prootWrites = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map;
      switch (call.method) {
        case 'runInProot':
          if (!useProot) throw PlatformException(code: 'proot-unavailable');
          // Execute the actual generated JavaScript with an in-memory filesystem.
          final command = args['command'] as String;
          expect(command, startsWith("node -e '"));
          final script =
              command.substring(9, command.length - 1).replaceAll("'\\''", "'");
          final result = await Process.run('node', [
            '-e',
            '''
const vm = require('node:vm');
let written;
const fs = {
  readFileSync: () => process.argv[2],
  mkdirSync: () => {},
  writeFileSync: (path, content) => { written = content; },
};
vm.runInNewContext(process.argv[1], {
  require: (name) => {
    if (name === 'fs') return fs;
    if (name === 'path') return require('node:path');
    throw new Error('Unexpected module: ' + name);
  },
});
process.stdout.write(written);
''',
            script,
            jsonEncode(original),
          ]);
          expect(result.exitCode, 0, reason: result.stderr.toString());
          written = jsonDecode(result.stdout as String) as Map<String, dynamic>;
          prootWrites++;
          return '';
        case 'readRootfsFile':
          return jsonEncode(original);
        case 'writeRootfsFile':
          directWrites++;
          written =
              jsonDecode(args['content'] as String) as Map<String, dynamic>;
          return true;
        default:
          throw StateError('Unexpected native call: ${call.method}');
      }
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('is registered with the exact api.trustedrouter.com endpoint', () {
    expect(AiProvider.all, contains(AiProvider.trustedrouter));
    final uri = Uri.parse(AiProvider.trustedrouter.baseUrl);
    expect(uri.scheme, 'https');
    expect(uri.host, 'api.trustedrouter.com');
    expect(uri.path, '/v1');
  });

  for (final proot in [false, true]) {
    final path = proot ? 'proot' : 'fallback';

    test('saves a TrustedRouter model through $path', () async {
      useProot = proot;
      await ProviderConfigService.saveProviderConfig(
        provider: AiProvider.trustedrouter,
        apiKey: 'test-only',
        model: 'deepseek/deepseek-v4-flash',
      );
      expect(written!['models']['providers']['trustedrouter'], {
        'apiKey': 'test-only',
        'baseUrl': 'https://api.trustedrouter.com/v1',
        'api': 'openai-completions',
        'headers': {'X-Title': 'OpenClaw Termux'},
        'models': [
          {
            'id': 'deepseek/deepseek-v4-flash',
            'name': 'deepseek/deepseek-v4-flash',
          },
        ],
      });
      expect(
        written!['agents']['defaults']['model']['primary'],
        'trustedrouter/deepseek/deepseek-v4-flash',
      );
      expect(
        written!['models']['providers']['custom'],
        original['models']['providers']['custom'],
      );
      expect(prootWrites, proot ? 1 : 0);
      expect(directWrites, proot ? 0 : 1);
    });

    test('no other provider gets a headers entry through $path', () async {
      useProot = proot;
      for (final provider in AiProvider.all) {
        if (provider == AiProvider.trustedrouter) continue;
        await ProviderConfigService.saveProviderConfig(
          provider: provider,
          apiKey: 'test-only',
          model: provider.defaultModels.first,
        );
        final saved = written!['models']['providers'][provider.id] as Map;
        expect(saved.containsKey('headers'), isFalse, reason: provider.id);
      }
    });
  }

  test('removal clears an active custom TrustedRouter model', () async {
    useProot = true;
    original['agents']['defaults']['model']['primary'] =
        'trustedrouter/moonshotai/kimi-k3';
    original['models']['providers']['trustedrouter'] = {
      'models': [
        {'id': 'moonshotai/kimi-k3'},
      ],
    };
    await ProviderConfigService.removeProviderConfig(
      provider: AiProvider.trustedrouter,
    );
    expect(
        written!['models']['providers'].containsKey('trustedrouter'), isFalse);
    expect(
      written!['agents']['defaults']['model'].containsKey('primary'),
      isFalse,
    );
  });

  // Both share a model ID with TrustedRouter: one bare, one qualified.
  for (final pair in [
    ['openrouter', 'anthropic/claude-sonnet-5.5'],
    ['aimlapi', 'aimlapi/anthropic/claude-sonnet-5.5'],
  ]) {
    test('removal keeps the same model saved by ${pair[0]}', () async {
      useProot = true;
      original['agents']['defaults']['model']['primary'] = pair[1];
      for (final id in [pair[0], 'trustedrouter']) {
        original['models']['providers'][id] = {
          'models': [
            {'id': 'anthropic/claude-sonnet-5.5'},
          ],
        };
      }
      await ProviderConfigService.removeProviderConfig(
        provider: AiProvider.trustedrouter,
      );
      expect(written!['models']['providers'].containsKey('trustedrouter'),
          isFalse);
      expect(written!['agents']['defaults']['model']['primary'], pair[1]);
    });
  }
}
