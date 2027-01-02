import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/models/addon_models.dart';
import '../../core/services/addon_service.dart';
import '../../core/services/jellyfin_addon_handler.dart';
import '../../core/services/js_plugin_service.dart';
import '../../core/services/settings_service.dart';
import '../../core/services/subsonic_addon_handler.dart';
import '../../core/theme/app_theme.dart';

class AddonInstallDialog extends StatefulWidget {
  final String? initialUrl;

  const AddonInstallDialog({super.key, this.initialUrl});

  static void show(BuildContext context, {String? initialUrl}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: AddonInstallDialog(initialUrl: initialUrl),
      ),
    );
  }

  @override
  State<AddonInstallDialog> createState() => _AddonInstallDialogState();
}

enum _InstallMode { url, navidrome, jellyfin, plugin }

class _AddonInstallDialogState extends State<AddonInstallDialog> {
  final _urlController = TextEditingController();
  final _pluginUrlController = TextEditingController();
  final _serverUrlController = TextEditingController();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  _InstallMode _mode = _InstallMode.url;
  bool _isLoading = false;
  String? _error;
  AddonManifest? _previewManifest;
  JsPluginRepo? _loadedRepo;

  @override
  void initState() {
    super.initState();
    if (widget.initialUrl != null && widget.initialUrl!.isNotEmpty) {
      _urlController.text = widget.initialUrl!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _fetchManifest();
      });
    }
  }

  @override
  void dispose() {
    _urlController.dispose();
    _pluginUrlController.dispose();
    _serverUrlController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<bool> _confirmThirdPartyPluginInstall(String sourceLabel) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded, color: Colors.amber, size: 32),
        title: const Text('Install Third-Party Plugin?'),
        content: Text(
          'You are about to install "$sourceLabel".\n\n'
          'Plugins run 3rd party code on your device. Only run a plugin if you have verified how it works and you trust the source.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Trust & Install'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _pickPluginFile() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final isAndroid = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
      final res = await FilePicker.platform.pickFiles(
        type: isAndroid ? FileType.any : FileType.custom,
        allowedExtensions: isAndroid ? null : const ['bbplugin', 'zip', 'js'],
        withData: true,
      );
      final file = res?.files.singleOrNull;
      if (file == null) {
        if (mounted) setState(() => _isLoading = false);
        return;
      }
      final lowerName = file.name.toLowerCase();
      if (!lowerName.endsWith('.bbplugin') &&
          !lowerName.endsWith('.zip') &&
          !lowerName.endsWith('.js')) {
        throw Exception('Please select a .bbplugin, .zip, or .js plugin file');
      }
      final bytes = file.bytes;
      if (bytes == null) {
        throw Exception('Could not read plugin file bytes');
      }
      if (!mounted) return;
      final ok = await _confirmThirdPartyPluginInstall(file.name);
      if (!ok) {
        if (mounted) setState(() => _isLoading = false);
        return;
      }
      final manifest = await JsPluginService.instance.installFromBytes(
        bytes,
        fileName: file.name,
      );
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Installed plugin "${manifest.name}"')),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceAll('Exception: ', '');
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _fetchPluginRepoOrUrl([String? overrideUrl]) async {
    final url = (overrideUrl ?? _pluginUrlController.text).trim();
    if (url.isEmpty) {
      setState(() => _error = 'Enter a repo JSON, manifest, .js, or .bbplugin URL');
      return;
    }
    setState(() {
      _isLoading = true;
      _error = null;
      _loadedRepo = null;
    });
    try {
      final lower = url.toLowerCase();
      if (lower.endsWith('.js') ||
          lower.endsWith('.zip') ||
          lower.endsWith('.bbplugin') ||
          lower.endsWith('manifest.json')) {
        final ok = await _confirmThirdPartyPluginInstall(
          Uri.tryParse(url)?.pathSegments.lastOrNull ?? url,
        );
        if (!ok) {
          if (mounted) setState(() => _isLoading = false);
          return;
        }
        final manifest = await JsPluginService.instance.installFromUrl(url);
        if (mounted) {
          Navigator.pop(context);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Installed plugin "${manifest.name}"')),
          );
        }
        return;
      }
      final repo = await JsPluginService.instance.fetchRepo(url);
      if (mounted) {
        setState(() {
          _loadedRepo = repo;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceAll('Exception: ', '');
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _installRepoEntry(JsRepoPluginEntry entry) async {
    final ok = await _confirmThirdPartyPluginInstall(entry.name);
    if (!ok) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final manifest = await JsPluginService.instance.installRepoEntry(entry);
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Installed plugin "${manifest.name}"')),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceAll('Exception: ', '');
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _connectMediaServer() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final settings = context.read<SettingsService>();
      final addons = context.read<AddonService>();
      final url = _serverUrlController.text.trim();
      final user = _usernameController.text.trim();
      final pass = _passwordController.text;
      if (_mode == _InstallMode.navidrome) {
        final handler = SubsonicAddonHandler(settingsService: settings);
        await handler.configureAndTest(
            serverUrl: url, username: user, password: pass);
        await addons.installUserAddon(handler);
        if (mounted) {
          Navigator.pop(context);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Connected Navidrome (Subsonic)')),
          );
        }
      } else {
        final handler = JellyfinAddonHandler(settingsService: settings);
        await handler.authenticateAndSave(
            serverUrl: url, username: user, password: pass);
        await addons.installUserAddon(handler);
        if (mounted) {
          Navigator.pop(context);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Connected Jellyfin')),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceAll('Exception: ', '');
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final s = AppStrings.of(context);

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: EdgeInsets.fromLTRB(
          24, 24, 24, 24 + MediaQuery.of(context).viewPadding.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _mode == _InstallMode.navidrome
                    ? 'Connect Navidrome'
                    : _mode == _InstallMode.jellyfin
                        ? 'Connect Jellyfin'
                        : _mode == _InstallMode.plugin
                            ? 'Install Plugin'
                            : s.installAddon,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_mode == _InstallMode.plugin) ...[
            TextField(
              controller: _pluginUrlController,
              decoration: InputDecoration(
                labelText: 'Repo JSON or Plugin URL',
                hintText: 'https://.../plugins.json or .bbplugin / .js',
                prefixIcon: const Icon(Icons.extension_outlined),
                errorText: _error,
              ),
              onSubmitted: (_) => _fetchPluginRepoOrUrl(),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isLoading ? null : _pickPluginFile,
                    icon: const Icon(Icons.upload_file_outlined, size: 17),
                    label: const Text('From File (.bbplugin / .js)'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed:
                        _isLoading ? null : () => _fetchPluginRepoOrUrl(),
                    icon: const Icon(Icons.download_outlined, size: 17),
                    label: const Text('Load / Install'),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (_loadedRepo != null) ...[
              Text(
                '${_loadedRepo!.name} (${_loadedRepo!.plugins.length})',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
              const SizedBox(height: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _loadedRepo!.plugins.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final p = _loadedRepo!.plugins[i];
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('${p.name} v${p.version}',
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: p.description != null
                          ? Text(p.description!,
                              maxLines: 1, overflow: TextOverflow.ellipsis)
                          : null,
                      trailing: TextButton(
                        onPressed:
                            _isLoading ? null : () => _installRepoEntry(p),
                        child: const Text('Install'),
                      ),
                    );
                  },
                ),
              ),
            ] else ...[
              Builder(builder: (_) {
                final repos = JsPluginService.instance.getSavedRepos();
                if (repos.isEmpty) {
                  return const Text(
                    'Warning: Plugins run 3rd party code on your device. Only install plugins if you have verified how they work and trust the source.',
                    style: TextStyle(fontSize: 12, color: Colors.amber),
                  );
                }
                return Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final r in repos)
                      InputChip(
                        label: Text(
                          Uri.tryParse(r)?.host ?? r,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onPressed: _isLoading
                            ? null
                            : () {
                                _pluginUrlController.text = r;
                                _fetchPluginRepoOrUrl(r);
                              },
                        onDeleted: () async {
                          await JsPluginService.instance.removeSavedRepo(r);
                          if (mounted) setState(() {});
                        },
                      ),
                  ],
                );
              }),
            ],
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: _isLoading
                  ? null
                  : () => setState(() {
                        _mode = _InstallMode.url;
                        _error = null;
                        _loadedRepo = null;
                      }),
              child: Text(s.cancel),
            ),
          ] else if (_mode != _InstallMode.url) ...[
            TextField(
              controller: _serverUrlController,
              decoration: InputDecoration(
                labelText: 'Server URL',
                hintText: _mode == _InstallMode.navidrome
                    ? 'https://music.example.com'
                    : 'https://jellyfin.example.com',
                prefixIcon: const Icon(Icons.dns_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _usernameController,
              decoration: const InputDecoration(
                labelText: 'Username',
                prefixIcon: Icon(Icons.person_outline),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _passwordController,
              obscureText: true,
              decoration: InputDecoration(
                labelText: 'Password',
                prefixIcon: const Icon(Icons.lock_outline),
                errorText: _error,
              ),
              onSubmitted: (_) => _connectMediaServer(),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _isLoading
                        ? null
                        : () => setState(() {
                              _mode = _InstallMode.url;
                              _error = null;
                            }),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: Text(s.cancel),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: _isLoading ? null : _connectMediaServer,
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: _isLoading
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                                color: Colors.black, strokeWidth: 2),
                          )
                        : const Text('Connect'),
                  ),
                ),
              ],
            ),
          ] else if (_previewManifest == null) ...[
            TextField(
              controller: _urlController,
              decoration: InputDecoration(
                labelText: s.addonUrlLabel,
                hintText: 'https://...',
                prefixIcon: const Icon(Icons.link),
                errorText: _error,
              ),
              onSubmitted: (_) => _fetchManifest(),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => setState(() {
                      _mode = _InstallMode.navidrome;
                      _error = null;
                    }),
                    icon: const Icon(Icons.album_outlined, size: 16),
                    label: const Text('Navidrome', style: TextStyle(fontSize: 12.5)),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => setState(() {
                      _mode = _InstallMode.jellyfin;
                      _error = null;
                    }),
                    icon: const Icon(Icons.dns_outlined, size: 16),
                    label: const Text('Jellyfin', style: TextStyle(fontSize: 12.5)),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                  ),
                ),
              ],
            ),
            if (!kIsWeb) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => setState(() {
                  _mode = _InstallMode.plugin;
                  _error = null;
                  _loadedRepo = null;
                }),
                icon: const Icon(Icons.extension_outlined, size: 16),
                label: const Text('Plugin (Repo or File)',
                    style: TextStyle(fontSize: 12.5)),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Text(
              s.addonManifestHint,
              style: const TextStyle(fontSize: 13, color: Colors.grey),
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: _isLoading ? null : _fetchManifest,
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
              child: _isLoading
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                          color: Colors.black, strokeWidth: 2),
                    )
                  : Text(s.fetchManifest),
            ),
          ] else ...[
            _buildPreviewCard(_previewManifest!, isDark),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => setState(() => _previewManifest = null),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    child: Text(s.cancel),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: ElevatedButton(
                    onPressed: _isLoading ? null : _installAddon,
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    child: _isLoading
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                                color: Colors.black, strokeWidth: 2),
                          )
                        : Text(s.installLabel),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  Widget _buildPreviewCard(AddonManifest manifest, bool isDark) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkCard : AppTheme.lightCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.primaryGreen.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: isDark ? Colors.white10 : Colors.black12,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: manifest.icon != null
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.network(
                          manifest.icon!,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) =>
                              const Icon(Icons.extension),
                        ),
                      )
                    : const Icon(Icons.extension),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      manifest.name,
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppTheme.primaryGreen.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            manifest.addonTypeLabel,
                            style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.primaryGreen),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'v${manifest.version}',
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark ? Colors.white54 : Colors.black54,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (manifest.description != null) ...[
            const SizedBox(height: 12),
            Text(
              manifest.description!,
              style: TextStyle(
                  fontSize: 14,
                  color: isDark ? Colors.white70 : Colors.black87),
            ),
          ],
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: manifest.resources.map((res) {
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: isDark ? Colors.white10 : Colors.black12,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  res.toUpperCase(),
                  style: const TextStyle(
                      fontSize: 10, fontWeight: FontWeight.w600),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Future<void> _fetchManifest() async {
    final url = _urlController.text.trim();
    if (url.isEmpty) return;

    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final addonService = context.read<AddonService>();
      final manifest = await addonService.previewManifest(url);
      setState(() {
        _previewManifest = manifest;
      });
    } catch (e) {
      setState(() {
        _error = e.toString().replaceAll('Exception: ', '');
      });
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _installAddon() async {
    final url = _urlController.text.trim();
    if (url.isEmpty) return;

    setState(() => _isLoading = true);

    try {
      final addonService = context.read<AddonService>();
      await addonService.installAddon(url);
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Installed ${_previewManifest?.name}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString().replaceAll('Exception: ', '')),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }
}
