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
  // The production code catches proot failures and falls back, so the mock
  // records each run here and the tests assert on it.
  late String? prootCommand;
  late ProcessResult? prootResult;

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
    prootCommand = null;
    prootResult = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map;
      switch (call.method) {
        case 'runInProot':
          if (!useProot) throw PlatformException(code: 'proot-unavailable');
          // Execute the actual generated JavaScript with an in-memory filesystem.
          final command = args['command'] as String;
          prootCommand = command;
          final script =
              command.substring(9, command.length - 1).replaceAll("'\\''", "'");
          final result = prootResult = await Process.run('node', [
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
          if (result.exitCode != 0) return '';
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

  void expectProotRanCleanly() {
    expect(prootCommand, startsWith("node -e '"));
    expect(prootResult, isNotNull);
    expect(prootResult!.exitCode, 0, reason: prootResult!.stderr.toString());
    expect(prootWrites, 1);
  }

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  for (final proot in [false, true]) {
    test('saves a Requesty model through ${proot ? 'proot' : 'fallback'}',
        () async {
      useProot = proot;
      await ProviderConfigService.saveProviderConfig(
        provider: AiProvider.requesty,
        apiKey: 'test-only',
        model: 'openai/gpt-4o-mini',
      );
      expect(written!['models']['providers']['requesty'], {
        'apiKey': 'test-only',
        'baseUrl': 'https://router.requesty.ai/v1',
        'api': 'openai-completions',
        'models': [
          {
            'id': 'openai/gpt-4o-mini',
            'name': 'openai/gpt-4o-mini',
          },
        ],
      });
      expect(
        written!['agents']['defaults']['model']['primary'],
        'requesty/openai/gpt-4o-mini',
      );
      if (proot) expectProotRanCleanly();
      expect(prootWrites, proot ? 1 : 0);
      expect(directWrites, proot ? 0 : 1);
    });
  }

  test('removal clears an active custom Requesty model', () async {
    useProot = true;
    original['agents']['defaults']['model']['primary'] =
        'requesty/xai/grok-4.6';
    original['models']['providers']['requesty'] = {
      'models': [
        {'id': 'xai/grok-4.6'},
      ],
    };
    await ProviderConfigService.removeProviderConfig(
      provider: AiProvider.requesty,
    );
    expectProotRanCleanly();
    expect(written!['models']['providers'].containsKey('requesty'), isFalse);
    expect(
      written!['agents']['defaults']['model'].containsKey('primary'),
      isFalse,
    );
  });

  test('removal keeps an unrelated active model', () async {
    useProot = true;
    original['models']['providers']['requesty'] = {
      'models': [
        {'id': 'xai/grok-4.6'},
      ],
    };
    await ProviderConfigService.removeProviderConfig(
      provider: AiProvider.requesty,
    );
    expectProotRanCleanly();
    expect(written!['models']['providers'].containsKey('requesty'), isFalse);
    expect(
      written!['agents']['defaults']['model']['primary'],
      'previous-model',
    );
  });

  // Requesty shares model IDs with MartLLM and DeepSeek. Removing one of
  // them must not clear an active model that another provider qualifies.
  for (final (removed, primary) in [
    (AiProvider.requesty, 'martllm/google/gemini-3.5-flash'),
    (AiProvider.martllm, 'requesty/google/gemini-3.5-flash'),
    (AiProvider.deepseek, 'requesty/deepseek/deepseek-chat'),
    (AiProvider.openai, 'requesty/openai/gpt-4o-mini'),
  ]) {
    test('removing ${removed.id} keeps the active $primary', () async {
      useProot = true;
      original['agents']['defaults']['model']['primary'] = primary;
      await ProviderConfigService.removeProviderConfig(provider: removed);
      expectProotRanCleanly();
      expect(written!['agents']['defaults']['model']['primary'], primary);
    });
  }

  test('removing DeepSeek still clears its unqualified model', () async {
    useProot = true;
    original['agents']['defaults']['model']['primary'] = 'deepseek-chat';
    await ProviderConfigService.removeProviderConfig(
      provider: AiProvider.deepseek,
    );
    expectProotRanCleanly();
    expect(
      written!['agents']['defaults']['model'].containsKey('primary'),
      isFalse,
    );
  });

  test('a qualified model reference belongs only to the provider it names', () {
    const ref = 'requesty/deepseek/deepseek-chat';
    expect(AiProvider.requesty.ownsModelRef(ref), isTrue);
    for (final provider in AiProvider.all) {
      if (provider.id == 'requesty') continue;
      expect(provider.ownsModelRef(ref), isFalse, reason: provider.id);
    }
    expect(AiProvider.deepseek.ownsModelRef('deepseek-chat'), isTrue);
    expect(AiProvider.requesty.ownsModelRef('deepseek-chat'), isFalse);
  });
}
