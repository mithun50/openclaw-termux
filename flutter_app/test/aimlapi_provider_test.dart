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

  test('is registered with the exact api.aimlapi.com endpoint', () {
    expect(AiProvider.all, contains(AiProvider.aimlapi));
    final uri = Uri.parse(AiProvider.aimlapi.baseUrl);
    expect(uri.scheme, 'https');
    expect(uri.host, 'api.aimlapi.com');
    expect(uri.path, '/v1');
    expect(AiProvider.aimlapi.api, 'openai-completions');
    expect(AiProvider.aimlapi.requiresApiKey, isTrue);
    expect(AiProvider.aimlapi.editableBaseUrl, isFalse);
  });

  test('suggests vendor-prefixed chat models', () {
    expect(AiProvider.aimlapi.defaultModels, isNotEmpty);
    for (final model in AiProvider.aimlapi.defaultModels) {
      expect(model, matches(RegExp(r'^[a-z0-9-]+/[A-Za-z0-9.\-]+$')));
    }
  });

  for (final proot in [false, true]) {
    test('saves an AI/ML API model through ${proot ? 'proot' : 'fallback'}',
        () async {
      useProot = proot;
      await ProviderConfigService.saveProviderConfig(
        provider: AiProvider.aimlapi,
        apiKey: 'test-only',
        model: 'deepseek/deepseek-v4.1-flash',
      );
      expect(written!['models']['providers']['aimlapi'], {
        'apiKey': 'test-only',
        'baseUrl': 'https://api.aimlapi.com/v1',
        'api': 'openai-completions',
        'models': [
          {
            'id': 'deepseek/deepseek-v4.1-flash',
            'name': 'deepseek/deepseek-v4.1-flash',
          },
        ],
      });
      expect(
        written!['agents']['defaults']['model']['primary'],
        'aimlapi/deepseek/deepseek-v4.1-flash',
      );
      expect(prootWrites, proot ? 1 : 0);
      expect(directWrites, proot ? 0 : 1);
    });
  }

  test('the key is stored only next to the api.aimlapi.com base URL', () async {
    await ProviderConfigService.saveProviderConfig(
      provider: AiProvider.aimlapi,
      apiKey: 'test-only',
      model: 'openai/gpt-5.4-mini',
    );
    final providers = written!['models']['providers'] as Map;
    // Another provider's host keeps its own settings and never gets the key.
    expect(providers['custom'], original['models']['providers']['custom']);
    for (final entry in providers.entries) {
      final value = entry.value as Map;
      if (value['apiKey'] == 'test-only') {
        expect(entry.key, 'aimlapi');
        expect(Uri.parse(value['baseUrl'] as String).host, 'api.aimlapi.com');
      }
    }
  });

  test('removal clears an active custom AI/ML API model', () async {
    useProot = true;
    original['agents']['defaults']['model']['primary'] =
        'aimlapi/moonshot/kimi-k3';
    original['models']['providers']['aimlapi'] = {
      'models': [
        {'id': 'moonshot/kimi-k3'},
      ],
    };
    await ProviderConfigService.removeProviderConfig(
      provider: AiProvider.aimlapi,
    );
    expect(prootWrites, 1);
    expect(written!['models']['providers'].containsKey('aimlapi'), isFalse);
    expect(
      written!['agents']['defaults']['model'].containsKey('primary'),
      isFalse,
    );
  });

  test('removal keeps another provider\'s active model', () async {
    useProot = true;
    original['models']['providers']['aimlapi'] = {
      'models': [
        {'id': 'moonshot/kimi-k3'},
      ],
    };
    await ProviderConfigService.removeProviderConfig(
      provider: AiProvider.aimlapi,
    );
    expect(written!['models']['providers'].containsKey('aimlapi'), isFalse);
    expect(
      written!['agents']['defaults']['model']['primary'],
      'previous-model',
    );
  });

  for (final pair in [
    [AiProvider.aimlapi, 'martllm/deepseek/deepseek-v4.1-flash'],
    [AiProvider.martllm, 'aimlapi/deepseek/deepseek-v4.1-flash'],
  ]) {
    final removed = pair[0] as AiProvider;
    final primary = pair[1] as String;
    test('removing ${removed.id} keeps the shared model active as $primary',
        () async {
      useProot = true;
      original['agents']['defaults']['model']['primary'] = primary;
      original['models']['providers'][removed.id] = {
        'models': [
          {'id': 'deepseek/deepseek-v4.1-flash'},
        ],
      };
      await ProviderConfigService.removeProviderConfig(provider: removed);
      expect(written!['models']['providers'].containsKey(removed.id), isFalse);
      expect(written!['agents']['defaults']['model']['primary'], primary);
    });
  }

  test('removal keeps a bare model saved by OpenRouter', () async {
    useProot = true;
    original['agents']['defaults']['model']['primary'] =
        'anthropic/claude-sonnet-4.6';
    original['models']['providers']['openrouter'] = {
      'models': [
        {'id': 'anthropic/claude-sonnet-4.6'},
      ],
    };
    original['models']['providers']['aimlapi'] = {
      'models': [
        {'id': 'anthropic/claude-sonnet-4.6'},
      ],
    };
    await ProviderConfigService.removeProviderConfig(
      provider: AiProvider.aimlapi,
    );
    expect(written!['models']['providers'].containsKey('aimlapi'), isFalse);
    expect(
      written!['agents']['defaults']['model']['primary'],
      'anthropic/claude-sonnet-4.6',
    );
  });

  test('a model saved by several providers has no unique saved owner', () {
    final providers = <String, dynamic>{
      'openrouter': {
        'models': [
          {'id': 'deepseek-ai/deepseek-r1'},
        ],
      },
      'nvidia': {
        'models': [
          {'id': 'deepseek-ai/deepseek-r1'},
        ],
      },
    };
    expect(AiProvider.savedOwner('deepseek-ai/deepseek-r1', providers), isNull);
  });

  test('qualified references belong only to their prefix owner', () {
    expect(
      AiProvider.qualifiedOwner('aimlapi/deepseek/deepseek-v4.1-flash'),
      AiProvider.aimlapi,
    );
    expect(
      AiProvider.qualifiedOwner('martllm/deepseek/deepseek-v4.1-flash'),
      AiProvider.martllm,
    );
    // Bare references (e.g. OpenRouter's vendor/model IDs) have no owner.
    expect(AiProvider.qualifiedOwner('openai/gpt-4o'), isNull);
    expect(AiProvider.qualifiedOwner('gpt-4o'), isNull);
  });

  test('saved config tells a bare OpenRouter ref from a qualified one', () {
    final providers = <String, dynamic>{
      'openrouter': {
        'models': [
          {'id': 'minimax/minimax-m2'},
        ],
      },
      'minimax': {
        'models': [
          {'id': 'MiniMax-M3'},
        ],
      },
      'aimlapi': {
        'models': [
          {'id': 'deepseek/deepseek-v4.1-flash'},
        ],
      },
    };
    expect(
      AiProvider.savedOwner('minimax/minimax-m2', providers),
      AiProvider.openrouter,
    );
    expect(
      AiProvider.savedOwner('minimax/MiniMax-M3', providers),
      AiProvider.minimax,
    );
    expect(
      AiProvider.savedOwner('aimlapi/deepseek/deepseek-v4.1-flash', providers),
      AiProvider.aimlapi,
    );
    // The bare ID is not AI/ML API's reference, and unknown refs have no owner.
    expect(
      AiProvider.savedOwner('deepseek/deepseek-v4.1-flash', providers),
      isNull,
    );
    expect(AiProvider.savedOwner('gpt-4o', providers), isNull);
  });

  test('saved config with a non-list models value is skipped', () {
    final providers = <String, dynamic>{
      'openrouter': {'models': 'minimax/minimax-m2'},
      'minimax': {
        'models': {'id': 'MiniMax-M3'},
      },
      'aimlapi': {
        'models': [
          {'id': 'deepseek/deepseek-v4.1-flash'},
        ],
      },
    };
    expect(AiProvider.savedOwner('minimax/minimax-m2', providers), isNull);
    expect(AiProvider.savedOwner('minimax/MiniMax-M3', providers), isNull);
    expect(
      AiProvider.savedOwner('aimlapi/deepseek/deepseek-v4.1-flash', providers),
      AiProvider.aimlapi,
    );
  });
}
