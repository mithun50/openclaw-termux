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

  test('is registered with the exact api.aiapi.network endpoint', () {
    expect(AiProvider.all, contains(AiProvider.aiapiNetwork));
    final uri = Uri.parse(AiProvider.aiapiNetwork.baseUrl);
    expect(uri.scheme, 'https');
    expect(uri.host, 'api.aiapi.network');
    expect(uri.path, '/v1');
    expect(AiProvider.aiapiNetwork.api, 'openai-completions');
    expect(AiProvider.aiapiNetwork.requiresApiKey, isTrue);
    expect(AiProvider.aiapiNetwork.editableBaseUrl, isFalse);
  });

  for (final proot in [false, true]) {
    test('saves an AI API model through ${proot ? 'proot' : 'fallback'}',
        () async {
      useProot = proot;
      await ProviderConfigService.saveProviderConfig(
        provider: AiProvider.aiapiNetwork,
        apiKey: 'test-only',
        model: 'deepseek-v4.1-flash',
      );
      expect(written!['models']['providers']['aiapi-network'], {
        'apiKey': 'test-only',
        'baseUrl': 'https://api.aiapi.network/v1',
        'api': 'openai-completions',
        'models': [
          {
            'id': 'deepseek-v4.1-flash',
            'name': 'deepseek-v4.1-flash',
          },
        ],
      });
      expect(
        written!['agents']['defaults']['model']['primary'],
        'aiapi-network/deepseek-v4.1-flash',
      );
      expect(prootWrites, proot ? 1 : 0);
      expect(directWrites, proot ? 0 : 1);
    });
  }

  test('the key is stored only next to the api.aiapi.network base URL',
      () async {
    await ProviderConfigService.saveProviderConfig(
      provider: AiProvider.aiapiNetwork,
      apiKey: 'test-only',
      model: 'glm-5.3-flash',
    );
    final providers = written!['models']['providers'] as Map;
    // Another provider's host keeps its own settings and never gets the key.
    expect(providers['custom'], original['models']['providers']['custom']);
    for (final entry in providers.entries) {
      final value = entry.value as Map;
      if (value['apiKey'] == 'test-only') {
        expect(entry.key, 'aiapi-network');
        expect(Uri.parse(value['baseUrl'] as String).host, 'api.aiapi.network');
      }
    }
  });

  test('removal clears an active custom AI API model', () async {
    useProot = true;
    original['agents']['defaults']['model']['primary'] =
        'aiapi-network/kimi-k3';
    original['models']['providers']['aiapi-network'] = {
      'models': [
        {'id': 'kimi-k3'},
      ],
    };
    await ProviderConfigService.removeProviderConfig(
      provider: AiProvider.aiapiNetwork,
    );
    expect(prootWrites, 1);
    expect(
        written!['models']['providers'].containsKey('aiapi-network'), isFalse);
    expect(
      written!['agents']['defaults']['model'].containsKey('primary'),
      isFalse,
    );
  });

  test('removal keeps a hand-added provider\'s active model', () async {
    useProot = true;
    original['agents']['defaults']['model']['primary'] =
        'custom/deepseek-v4.1-flash';
    original['models']['providers']['aiapi-network'] = {
      'models': [
        {'id': 'deepseek-v4.1-flash'},
      ],
    };
    await ProviderConfigService.removeProviderConfig(
      provider: AiProvider.aiapiNetwork,
    );
    expect(
        written!['models']['providers'].containsKey('aiapi-network'), isFalse);
    expect(
      written!['agents']['defaults']['model']['primary'],
      'custom/deepseek-v4.1-flash',
    );
  });
}
