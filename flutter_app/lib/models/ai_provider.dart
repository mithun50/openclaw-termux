import 'package:flutter/material.dart';

/// Metadata for an AI model provider that can be configured
/// to power the OpenClaw gateway.
class AiProvider {
  final String id;
  final String name;
  final String description;
  final IconData icon;
  final Color color;
  final String baseUrl;
  final List<String> defaultModels;

  /// Previous choices still recognized in saved configurations, never suggested.
  final List<String> legacyModels;
  final String apiKeyHint;

  Iterable<String> get knownModels => [...defaultModels, ...legacyModels];

  /// Explicit OpenClaw provider API flavour (e.g. `ollama`). Written to
  /// `models.providers.<id>.api` when set; omitted otherwise.
  final String? api;

  /// False for local runtimes that need no real credential (e.g. Ollama).
  final bool requiresApiKey;

  /// Placeholder credential written when the user supplies none.
  final String? defaultApiKey;

  /// Whether the user can point this provider at a different host.
  final bool editableBaseUrl;

  /// Optional per-provider request budget, for slow local models.
  final int? timeoutSeconds;

  const AiProvider({
    required this.id,
    required this.name,
    required this.description,
    required this.icon,
    required this.color,
    required this.baseUrl,
    required this.defaultModels,
    this.legacyModels = const [],
    required this.apiKeyHint,
    this.api,
    this.requiresApiKey = true,
    this.defaultApiKey,
    this.editableBaseUrl = false,
    this.timeoutSeconds,
  });

  static const anthropic = AiProvider(
    id: 'anthropic',
    name: 'Anthropic',
    description: 'Claude models - advanced reasoning and coding',
    icon: Icons.psychology,
    color: Color(0xFFD97706),
    baseUrl: 'https://api.anthropic.com/v1',
    defaultModels: [
      'claude-sonnet-4-20250514',
      'claude-opus-4-20250514',
      'claude-haiku-4-20250506',
    ],
    apiKeyHint: 'sk-ant-...',
  );

  static const openai = AiProvider(
    id: 'openai',
    name: 'OpenAI',
    description: 'GPT and o-series models',
    icon: Icons.auto_awesome,
    color: Color(0xFF10A37F),
    baseUrl: 'https://api.openai.com/v1',
    defaultModels: [
      'gpt-4o',
      'gpt-4o-mini',
      'o1',
      'o1-mini',
      'gpt-4-turbo',
    ],
    apiKeyHint: 'sk-...',
  );

  static const google = AiProvider(
    id: 'google',
    name: 'Google Gemini',
    description: 'Gemini family of multimodal models',
    icon: Icons.diamond,
    color: Color(0xFF4285F4),
    baseUrl: 'https://generativelanguage.googleapis.com/v1beta',
    defaultModels: [
      'gemini-2.5-pro',
      'gemini-2.5-flash',
      'gemini-2.0-flash',
      'gemini-1.5-pro',
    ],
    apiKeyHint: 'AIza...',
  );

  static const openrouter = AiProvider(
    id: 'openrouter',
    name: 'OpenRouter',
    description: 'Unified API for hundreds of models',
    icon: Icons.route,
    color: Color(0xFF6366F1),
    baseUrl: 'https://openrouter.ai/api/v1',
    defaultModels: [
      'anthropic/claude-sonnet-4',
      'openai/gpt-4o',
      'google/gemini-2.5-pro',
      'meta-llama/llama-3.1-405b-instruct',
    ],
    apiKeyHint: 'sk-or-...',
  );

  static const nvidia = AiProvider(
    id: 'nvidia',
    name: 'NVIDIA NIM',
    description: 'GPU-optimized inference endpoints',
    icon: Icons.memory,
    color: Color(0xFF76B900),
    baseUrl: 'https://integrate.api.nvidia.com/v1',
    defaultModels: [
      'meta/llama-3.1-405b-instruct',
      'meta/llama-3.1-70b-instruct',
      'meta/llama-3.3-70b-instruct',
      'nvidia/nemotron-4-340b-instruct',
      'deepseek-ai/deepseek-r1',
    ],
    apiKeyHint: 'nvapi-...',
  );

  static const deepseek = AiProvider(
    id: 'deepseek',
    name: 'DeepSeek',
    description: 'High-performance open models',
    icon: Icons.explore,
    color: Color(0xFF0EA5E9),
    baseUrl: 'https://api.deepseek.com/v1',
    defaultModels: [
      'deepseek-chat',
      'deepseek-reasoner',
    ],
    apiKeyHint: 'sk-...',
  );

  static const xai = AiProvider(
    id: 'xai',
    name: 'xAI',
    description: 'Grok models from xAI',
    icon: Icons.bolt,
    color: Color(0xFFEF4444),
    baseUrl: 'https://api.x.ai/v1',
    defaultModels: [
      'grok-3',
      'grok-3-mini',
      'grok-2',
    ],
    apiKeyHint: 'xai-...',
  );

  static const minimax = AiProvider(
    id: 'minimax',
    name: 'MiniMax',
    description: 'MiniMax models with long-context reasoning',
    icon: Icons.all_inclusive,
    color: Color(0xFF8B5CF6),
    baseUrl: 'https://api.minimax.io/v1',
    api: 'openai-completions',
    defaultModels: [
      'MiniMax-M3.1-Flash',
      'MiniMax-M3',
    ],
    legacyModels: ['MiniMax-M2.7'],
    apiKeyHint: 'sk-...',
  );

  static const martllm = AiProvider(
    id: 'martllm',
    name: 'MartLLM',
    description: 'One prepaid key for DeepSeek, Claude, Gemini and Qwen models',
    icon: Icons.hub,
    color: Color(0xFF0D9488),
    baseUrl: 'https://api.martllm.com/v1',
    api: 'openai-completions',
    defaultModels: [
      'deepseek/deepseek-v4.1-flash',
      'anthropic/claude-sonnet-4.6',
      'google/gemini-3.5-flash',
      'qwen/qwen3-coder',
    ],
    apiKeyHint: 'ull_...',
  );

  static const aimlapi = AiProvider(
    id: 'aimlapi',
    name: 'AI/ML API',
    description:
        'One OpenAI-compatible key for GPT, Claude, Gemini and DeepSeek',
    icon: Icons.layers,
    color: Color(0xFF2563EB),
    baseUrl: 'https://api.aimlapi.com/v1',
    api: 'openai-completions',
    defaultModels: [
      'deepseek/deepseek-v4.1-flash',
      'anthropic/claude-sonnet-4.6',
      'google/gemini-3.5-flash',
      'openai/gpt-5.4-mini',
    ],
    apiKeyHint: 'your AI/ML API key',
  );

  static const flatkey = AiProvider(
    id: 'flatkey',
    name: 'Flatkey',
    description: 'One prepaid key for DeepSeek, GLM, Kimi and Qwen models',
    icon: Icons.vpn_key,
    color: Color(0xFF6D28D9),
    baseUrl: 'https://router.flatkey.ai/v1',
    api: 'openai-completions',
    defaultModels: [
      'deepseek-v4-1-flash-1214',
      'glm-5.4',
      'kimi-k3',
      'qwen3.8-max',
    ],
    apiKeyHint: 'sk-...',
  );

  /// Local/self-hosted Ollama.
  ///
  /// OpenClaw talks to Ollama's **native** API (`/api/chat`), so the base URL
  /// must NOT include `/v1` - the OpenAI-compatible path breaks tool calling.
  /// `api: "ollama"` pins native behaviour explicitly. A placeholder key is
  /// used because OpenClaw only needs a non-empty credential for availability
  /// checks on a local host.
  static const ollama = AiProvider(
    id: 'ollama',
    name: 'Ollama',
    description: 'Local and self-hosted open models (no API key needed)',
    icon: Icons.dns,
    color: Color(0xFF0F172A),
    baseUrl: 'http://127.0.0.1:11434',
    api: 'ollama',
    requiresApiKey: false,
    defaultApiKey: 'ollama-local',
    editableBaseUrl: true,
    timeoutSeconds: 300,
    defaultModels: [
      'qwen3:8b',
      'qwen3:32b',
      'llama3.3',
      'gemma3:12b',
      'deepseek-r1:8b',
    ],
    apiKeyHint: 'leave blank for a local Ollama host',
  );

  /// Whether an active [modelRef] that no provider's prefix or saved config
  /// claims is one of this provider's models. Providers with an explicit api
  /// flavour save `<provider id>/<model>`, so a known ID behind any other
  /// qualifier (e.g. `moonshot/kimi-k3`) is never theirs, even when this app
  /// does not list that provider.
  bool matchesKnownModel(String modelRef) => knownModels.any(
        (m) => api != null ? modelRef.startsWith(m) : modelRef.contains(m),
      );

  /// The provider that owns a `<provider id>/<model>` reference, or null for
  /// a bare reference. Only providers with an explicit api flavour save
  /// qualified references; several of them suggest the same vendor model IDs
  /// (e.g. MartLLM and AI/ML API), so ownership must come from the prefix.
  static AiProvider? qualifiedOwner(String modelRef) {
    for (final provider in all) {
      if (provider.api != null && modelRef.startsWith('${provider.id}/')) {
        return provider;
      }
    }
    return null;
  }

  /// The configured provider whose saved model produced [modelRef], or null
  /// when none or several did (several bare entries can save the same ID, so
  /// the owner is ambiguous). [providers] is `models.providers` from the
  /// config. This tells a bare vendor-prefixed ID saved by e.g. OpenRouter
  /// (`minimax/minimax-m2`) apart from a qualified MiniMax reference.
  static AiProvider? savedOwner(
    String modelRef,
    Map<String, dynamic> providers,
  ) {
    AiProvider? owner;
    for (final provider in all) {
      final config = providers[provider.id];
      if (config is! Map) continue;
      final models = config['models'];
      if (models is! List) continue;
      for (final entry in models) {
        if (entry is! Map || entry['id'] is! String) continue;
        final id = entry['id'] as String;
        final ref = provider.api != null ? '${provider.id}/$id' : id;
        if (ref != modelRef) continue;
        if (owner != null && owner != provider) return null;
        owner = provider;
      }
    }
    return owner;
  }

  /// All available AI providers.
  static const all = [
    anthropic,
    openai,
    google,
    openrouter,
    nvidia,
    deepseek,
    xai,
    minimax,
    martllm,
    aimlapi,
    flatkey,
    ollama,
  ];
}
