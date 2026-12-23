import 'package:flutter/material.dart';
import '../app.dart';
import '../models/ai_provider.dart';
import '../services/provider_config_service.dart';
import 'provider_detail_screen.dart';

/// Lists all AI providers with their configuration status.
class ProvidersScreen extends StatefulWidget {
  const ProvidersScreen({super.key});

  @override
  State<ProvidersScreen> createState() => _ProvidersScreenState();
}

class _ProvidersScreenState extends State<ProvidersScreen> {
  String? _activeModel;
  Map<String, dynamic> _providers = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final config = await ProviderConfigService.readConfig();
    if (mounted) {
      setState(() {
        _activeModel = config['activeModel'] as String?;
        _providers = config['providers'] as Map<String, dynamic>? ?? {};
        _loading = false;
      });
    }
  }

  String? _minimaxModel(Map<String, dynamic>? config) {
    final savedModels = (config?['models'] as List?)
            ?.whereType<Map>()
            .map((entry) => entry['id'])
            .whereType<String>()
            .toList() ??
        <String>[];
    final active = _activeModel;
    if (active != null &&
        (active.startsWith('minimax/') ||
            AiProvider.minimax.knownModels.contains(active) ||
            savedModels.contains(active))) {
      return active;
    }
    // A different provider's active model must not replace this saved choice
    // or prevent a new MiniMax configuration from using its default.
    return savedModels.isEmpty ? null : savedModels.first;
  }

  /// The API model ID last saved for a provider whose references are
  /// `<provider id>/<model>` (explicit api flavour), or null when it has none.
  /// Another provider's active model is never returned.
  String? _prefixedModel(AiProvider provider, Map<String, dynamic>? config) {
    final prefix = '${provider.id}/';
    final active = _activeModel;
if (active != null &&
        active.startsWith(prefix) &&
        ((config?['models'] as List?) ?? const []).any(
          (entry) =>
              entry is Map &&
              entry['id'] == active.substring(prefix.length),
        )) {
      return active.substring(prefix.length);
    }
    for (final entry in (config?['models'] as List?) ?? const []) {
      if (entry is Map && entry['id'] is String) return entry['id'] as String;
    }
    return null;
  }

  Future<void> _openProvider(AiProvider provider) async {
    final providerConfig = _providers[provider.id] as Map<String, dynamic>?;
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ProviderDetailScreen(
          provider: provider,
          existingApiKey: providerConfig?['apiKey'] as String?,
          existingModel: provider.id == 'minimax'
              ? _minimaxModel(providerConfig)
              : provider.api != null
                  ? _prefixedModel(provider, providerConfig)
                  : _activeModel,
        ),
      ),
    );
    if (result == true) {
      _refresh();
    }
  }

  String _statusLabel(AiProvider provider) {
    final isConfigured = _providers.containsKey(provider.id);
    if (!isConfigured) return '';
    // Check if the active model belongs to this provider
    if (_activeModel != null) {
      // A qualified reference belongs only to its prefix owner; substring
      // matching would also mark providers that suggest the same model IDs.
      // The saved config decides first, so a bare vendor-prefixed ID saved by
      // OpenRouter is not taken for a qualified reference of another provider.
      final owner = AiProvider.savedOwner(_activeModel!, _providers) ??
          AiProvider.qualifiedOwner(_activeModel!);
      final isActive = owner != null
          ? owner.id == provider.id
          : provider.knownModels.any((m) => _activeModel!.contains(m)) ||
              _activeModel!.contains(provider.id);
      if (isActive) return 'Active';
    }
    return 'Configured';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(title: const Text('AI Providers')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Active model card
                if (_activeModel != null && _activeModel!.isNotEmpty) ...[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppColors.statusGreen.withAlpha(25),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.check_circle,
                              color: AppColors.statusGreen,
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Active Model',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: AppColors.statusGreen,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _activeModel!,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                Text(
                  'Select a provider to configure its API key and model.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                for (final provider in AiProvider.all)
                  _buildProviderCard(theme, provider, isDark),
              ],
            ),
    );
  }

  Widget _buildProviderCard(ThemeData theme, AiProvider provider, bool isDark) {
    final iconBg = isDark ? AppColors.darkSurfaceAlt : const Color(0xFFF3F4F6);
    final status = _statusLabel(provider);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: () => _openProvider(provider),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(provider.icon, color: provider.color),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          provider.name,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (status.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: (status == 'Active'
                                      ? AppColors.statusGreen
                                      : AppColors.statusAmber)
                                  .withAlpha(25),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              status,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: status == 'Active'
                                    ? AppColors.statusGreen
                                    : AppColors.statusAmber,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      provider.description,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}
