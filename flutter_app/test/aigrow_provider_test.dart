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
              final script = command
                  .substring(9, command.length - 1)
                  .replaceAll("'\\''", "'");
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
              written =
                  jsonDecode(result.stdout as String) as Map<String, dynamic>;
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

  for (final proot in [false, true]) {
    test('saves an AIGROW model through ${proot ? 'proot' : 'fallback'}',
        () async {
      useProot = proot;
      await ProviderConfigService.saveProviderConfig(
        provider: AiProvider.aigrow,
        apiKey: 'test-only',
        model: 'claude-haiku-5.5',
      );
      expect(written!['models']['providers']['aigrow'], {
        'apiKey': 'test-only',
        'baseUrl': 'https://aigrow.gg/v1',
        'api': 'openai-completions',
        'models': [
          {
            'id': 'claude-haiku-5.5',
            'name': 'claude-haiku-5.5',
          },
        ],
      });
      expect(
        written!['agents']['defaults']['model']['primary'],
        'aigrow/claude-haiku-5.5',
      );
      // The rest of the user's configuration survives the save.
      expect(
        written!['models']['providers']['custom'],
        original['models']['providers']['custom'],
      );
      expect(
        written!['agents']['defaults']['model']['fallbacks'],
        ['backup-model'],
      );
      expect(written!['gateway'], original['gateway']);
      expect(prootWrites, proot ? 1 : 0);
      expect(directWrites, proot ? 0 : 1);
    });
  }

  test('removal clears an active custom AIGROW model', () async {
    useProot = true;
    original['agents']['defaults']['model']['primary'] =
        'aigrow/kimi-k3.1-pro';
    original['models']['providers']['aigrow'] = {
      'models': [
        {'id': 'kimi-k3.1-pro'},
      ],
    };
    await ProviderConfigService.removeProviderConfig(
      provider: AiProvider.aigrow,
    );
    expect(prootWrites, 1);
    expect(written!['models']['providers'].containsKey('aigrow'), isFalse);
    expect(
      written!['agents']['defaults']['model'].containsKey('primary'),
      isFalse,
    );
  });

  // OpenRouter saves bare references, AI/ML API qualified ones. Both contain an
  // AIGROW model ID here, so only the ownership checks keep them.
  for (final (provider, model, active) in [
    ('openrouter', 'anthropic/claude-haiku-5.5', 'anthropic/claude-haiku-5.5'),
    ('aimlapi', 'claude-haiku-5.5', 'aimlapi/claude-haiku-5.5'),
  ]) {
    test('removal keeps the active model of $provider', () async {
      useProot = true;
      original['agents']['defaults']['model']['primary'] = active;
      original['models']['providers'][provider] = {
        'models': [
          {'id': model},
        ],
      };
      original['models']['providers']['aigrow'] = {
        'models': [
          {'id': 'claude-haiku-5.5'},
        ],
      };
      await ProviderConfigService.removeProviderConfig(
        provider: AiProvider.aigrow,
      );
      expect(written!['models']['providers'].containsKey('aigrow'), isFalse);
      expect(written!['models']['providers'].containsKey(provider), isTrue);
      expect(written!['agents']['defaults']['model']['primary'], active);
    });
  }

  test('removal fails without writing when proot is unavailable', () async {
    await expectLater(
      ProviderConfigService.removeProviderConfig(provider: AiProvider.aigrow),
      throwsA(isA<PlatformException>()),
    );
    expect(written, isNull);
  });
}
