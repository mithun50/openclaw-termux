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
              {'id': 'custom-model'},
            ],
          },
        },
      },
      'agents': {
        'defaults': {
          'model': {'primary': 'previous-model'},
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

  test('is registered with the exact router.flatkey.ai endpoint', () {
    expect(AiProvider.all, contains(AiProvider.flatkey));
    final uri = Uri.parse(AiProvider.flatkey.baseUrl);
    expect(uri.scheme, 'https');
    expect(uri.host, 'router.flatkey.ai');
    expect(uri.path, '/v1');
    expect(AiProvider.flatkey.api, 'openai-completions');
  });

  for (final proot in [false, true]) {
    test('saves a Flatkey model through ${proot ? 'proot' : 'fallback'}',
        () async {
      useProot = proot;
      await ProviderConfigService.saveProviderConfig(
        provider: AiProvider.flatkey,
        apiKey: 'test-only',
        model: 'deepseek-v4-1-flash-1214',
      );
      final providers = written!['models']['providers'] as Map;
      expect(providers['flatkey'], {
        'apiKey': 'test-only',
        'baseUrl': 'https://router.flatkey.ai/v1',
        'api': 'openai-completions',
        'models': [
          {
            'id': 'deepseek-v4-1-flash-1214',
            'name': 'deepseek-v4-1-flash-1214',
          },
        ],
      });
      // The key goes nowhere else: the other provider keeps its own settings.
      expect(providers['custom'], original['models']['providers']['custom']);
      expect(
        written!['agents']['defaults']['model']['primary'],
        'flatkey/deepseek-v4-1-flash-1214',
      );
      expect(prootWrites, proot ? 1 : 0);
      expect(directWrites, proot ? 0 : 1);
    });
  }

  test('removal clears an active custom Flatkey model', () async {
    useProot = true;
    original['agents']['defaults']['model']['primary'] = 'flatkey/grok-4.7';
    original['models']['providers']['flatkey'] = {
      'models': [
        {'id': 'grok-4.7'},
      ],
    };
    await ProviderConfigService.removeProviderConfig(
      provider: AiProvider.flatkey,
    );
    expect(prootWrites, 1);
    expect(written!['models']['providers'].containsKey('flatkey'), isFalse);
    expect(
      written!['agents']['defaults']['model'].containsKey('primary'),
      isFalse,
    );
  });

  // Flatkey's IDs carry no vendor prefix, so OpenRouter's and AI/ML API's
  // longer names for the same model contain them.
  for (final other in [AiProvider.openrouter, AiProvider.aimlapi]) {
    test('removal keeps the same model saved by ${other.id}', () async {
      useProot = true;
      const model = 'moonshotai/kimi-k3';
      final primary = other.api != null ? '${other.id}/$model' : model;
      original['agents']['defaults']['model']['primary'] = primary;
      original['models']['providers'][other.id] = {
        'models': [
          {'id': model},
        ],
      };
      original['models']['providers']['flatkey'] = {
        'models': [
          {'id': 'kimi-k3'},
        ],
      };
      await ProviderConfigService.removeProviderConfig(
        provider: AiProvider.flatkey,
      );
      expect(written!['models']['providers'].containsKey('flatkey'), isFalse);
      expect(written!['agents']['defaults']['model']['primary'], primary);
    });
  }

  // Entries this app does not list, such as a hand-written `moonshot` one, own
  // their references too.
  test('removal keeps the model of a provider the app does not list', () async {
    useProot = true;
    original['agents']['defaults']['model']['primary'] = 'moonshot/kimi-k3';
    for (final id in ['moonshot', 'flatkey']) {
      original['models']['providers'][id] = {
        'models': [
          {'id': 'kimi-k3'},
        ],
      };
    }
    await ProviderConfigService.removeProviderConfig(
      provider: AiProvider.flatkey,
    );
    expect(written!['models']['providers'].containsKey('flatkey'), isFalse);
    expect(written!['models']['providers'].containsKey('moonshot'), isTrue);
    expect(
      written!['agents']['defaults']['model']['primary'],
      'moonshot/kimi-k3',
    );
  });

  test('a Flatkey model ID behind another qualifier is not a Flatkey model',
      () {
    expect(AiProvider.flatkey.matchesKnownModel('moonshot/kimi-k3'), isFalse);
    expect(AiProvider.flatkey.matchesKnownModel('kimi-k3'), isTrue);
    // Providers without an explicit api flavour keep matching anywhere.
    expect(
      AiProvider.openai.matchesKnownModel('openrouter/openai/gpt-4o'),
      isTrue,
    );
  });

  test('a saved Flatkey reference belongs to Flatkey only', () {
    final providers = <String, dynamic>{
      'openrouter': {
        'models': [
          {'id': 'moonshotai/kimi-k3'},
        ],
      },
      'flatkey': {
        'models': [
          {'id': 'kimi-k3'},
        ],
      },
    };
    expect(
      AiProvider.savedOwner('flatkey/kimi-k3', providers),
      AiProvider.flatkey,
    );
    expect(
      AiProvider.savedOwner('moonshotai/kimi-k3', providers),
      AiProvider.openrouter,
    );
    expect(
      AiProvider.qualifiedOwner('flatkey/kimi-k3'),
      AiProvider.flatkey,
    );
  });
}
