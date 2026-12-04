import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_log_handler/flutter_log_handler.dart';
import 'package:provider/provider.dart';
import 'package:silky_scroll/silky_scroll.dart';

import '../../core/services/diagnostic_log_service.dart';
import '../../core/services/settings_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/app_toast.dart';
import '../../core/utils/platform_helper.dart';

class BeatBossLogsScreen extends StatefulWidget {
  const BeatBossLogsScreen({super.key});

  @override
  State<BeatBossLogsScreen> createState() => _BeatBossLogsScreenState();
}

class _BeatBossLogsScreenState extends State<BeatBossLogsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  List<AppLogHive> _logs = const [];
  bool _loading = true;
  LogLevelHive? _levelFilter;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _loadLogs();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadLogs() async {
    if (!mounted) return;
    setState(() => _loading = true);
    final items = await DiagnosticLogService.fetchLogs(
      limit: 500,
      level: _levelFilter,
    );
    if (!mounted) return;
    setState(() {
      _logs = items;
      _loading = false;
    });
  }

  List<AppLogHive> get _filteredLogs {
    if (_query.isEmpty) return _logs;
    final q = _query.toLowerCase();
    return _logs.where((log) {
      return log.message.toLowerCase().contains(q) ||
          (log.stackTrace?.toLowerCase().contains(q) ?? false) ||
          (log.route?.toLowerCase().contains(q) ?? false);
    }).toList();
  }

  String _formatTimestamp(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} '
        '${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
  }

  String _formatLogsAsText(List<AppLogHive> logs) {
    final buf = StringBuffer();
    for (final log in logs) {
      buf.writeln(
          '[${log.level.name.toUpperCase()}] ${_formatTimestamp(log.timestamp)}'
          '${log.route != null ? ' (${log.route})' : ''}');
      buf.writeln(log.message);
      if (log.stackTrace != null && log.stackTrace!.isNotEmpty) {
        buf.writeln(log.stackTrace);
      }
      buf.writeln('---');
    }
    return buf.toString();
  }

  Future<void> _copyAll() async {
    final items = _filteredLogs;
    if (items.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: _formatLogsAsText(items)));
    if (mounted) {
      AppToast.show(context, 'Copied ${items.length} log entries');
    }
  }

  Future<void> _exportLogs(String ext) async {
    final items = _filteredLogs;
    if (items.isEmpty) {
      if (mounted) AppToast.show(context, 'No logs to export');
      return;
    }

    if (!kIsWeb && (PlatformHelper.isAndroid || PlatformHelper.isIOS)) {
      await LogServiceHive.to.shareLogsStreamed(
        format: ext == 'json' ? LogExportFormat.json : LogExportFormat.txt,
      );
      return;
    }

    final content = ext == 'json'
        ? const JsonEncoder.withIndent('  ')
            .convert(items.map((e) => e.toJson()).toList())
        : _formatLogsAsText(items);

    final savePath = await FilePicker.platform.saveFile(
      dialogTitle: 'Export BeatBoss Logs',
      fileName: 'beatboss_logs_${DateTime.now().millisecondsSinceEpoch}.$ext',
      allowedExtensions: [ext],
      type: FileType.custom,
    );
    if (savePath == null) return;
    await File(savePath).writeAsString(content);
    if (mounted) {
      AppToast.show(context, 'Exported ${items.length} logs to $savePath');
    }
  }

  Future<void> _clearLogs() async {
    await DiagnosticLogService.clearLogs();
    await _loadLogs();
    if (mounted) AppToast.show(context, 'Logs cleared');
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final isDark = settings.isDarkMode;
    final bg = isDark ? AppTheme.darkBackground : AppTheme.lightBackground;
    final card = isDark ? AppTheme.darkCard : AppTheme.lightCard;
    final border = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.08);
    final items = _filteredLogs;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Crash & App Logs',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _loadLogs,
          ),
          IconButton(
            tooltip: 'Copy all',
            icon: const Icon(Icons.copy_rounded),
            onPressed: items.isEmpty ? null : _copyAll,
          ),
          PopupMenuButton<String>(
            tooltip: 'Export / Clear',
            onSelected: (val) {
              if (val == 'txt' || val == 'json') {
                _exportLogs(val);
              } else if (val == 'clear') {
                _clearLogs();
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'txt', child: Text('Export as .txt')),
              PopupMenuItem(value: 'json', child: Text('Export as .json')),
              PopupMenuDivider(),
              PopupMenuItem(value: 'clear', child: Text('Clear all logs')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(
              children: [
                Material(
                  color: card,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: border),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: SwitchListTile(
                    title: const Text(
                      'Diagnostic & Crash Logging',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      settings.enableDiagnosticLogging
                          ? 'Active: capturing crashes and playback events'
                          : 'Off by default to save RAM. Enable when reproducing issues.',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.white60 : Colors.black54,
                      ),
                    ),
                    value: settings.enableDiagnosticLogging,
                    activeThumbColor: AppTheme.primaryGreen,
                    onChanged: (val) async {
                      await settings.setEnableDiagnosticLogging(val);
                      if (val) {
                        await DiagnosticLogService.initIfEnabled(true);
                      } else {
                        DiagnosticLogService.setEnabled(false);
                      }
                      await _loadLogs();
                    },
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _query = v.trim()),
                  decoration: InputDecoration(
                    hintText: 'Search messages, routes, or stack traces...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _query = '');
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: card,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: border),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _FilterPill(
                        label: 'All',
                        selected: _levelFilter == null,
                        isDark: isDark,
                        onTap: () {
                          setState(() => _levelFilter = null);
                          _loadLogs();
                        },
                      ),
                      const SizedBox(width: 8),
                      _FilterPill(
                        label: 'Errors',
                        selected: _levelFilter == LogLevelHive.error,
                        accent: Colors.redAccent,
                        isDark: isDark,
                        onTap: () {
                          setState(() => _levelFilter = LogLevelHive.error);
                          _loadLogs();
                        },
                      ),
                      const SizedBox(width: 8),
                      _FilterPill(
                        label: 'Warnings',
                        selected: _levelFilter == LogLevelHive.warning,
                        accent: Colors.amber,
                        isDark: isDark,
                        onTap: () {
                          setState(() => _levelFilter = LogLevelHive.warning);
                          _loadLogs();
                        },
                      ),
                      const SizedBox(width: 8),
                      _FilterPill(
                        label: 'Info',
                        selected: _levelFilter == LogLevelHive.info,
                        accent: AppTheme.primaryGreen,
                        isDark: isDark,
                        onTap: () {
                          setState(() => _levelFilter = LogLevelHive.info);
                          _loadLogs();
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : !DiagnosticLogService.isInitialized
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'Logging is currently off.\nTurn on "Diagnostic & Crash Logging" above to record crashes and events.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: isDark ? Colors.white54 : Colors.black54,
                            ),
                          ),
                        ),
                      )
                    : items.isEmpty
                        ? Center(
                            child: Text(
                              'No matching logs yet.',
                              style: TextStyle(
                                color: isDark ? Colors.white54 : Colors.black54,
                              ),
                            ),
                          )
                        : SilkyScroll(
                            builder: (context, controller, physics, _) =>
                                ListView.separated(
                              controller: controller,
                              physics: AlwaysScrollableScrollPhysics(
                                parent: physics,
                              ),
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                              itemCount: items.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (context, i) => _LogCard(
                                log: items[i],
                                timestamp: _formatTimestamp(items[i].timestamp),
                                isDark: isDark,
                                cardColor: card,
                                borderColor: border,
                              ),
                            ),
                          ),
          ),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  final String label;
  final bool selected;
  final Color? accent;
  final bool isDark;
  final VoidCallback onTap;

  const _FilterPill({
    required this.label,
    required this.selected,
    this.accent,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = accent ?? AppTheme.primaryGreen;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: color.withValues(alpha: 0.2),
      labelStyle: TextStyle(
        color: selected ? color : (isDark ? Colors.white70 : Colors.black87),
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
      ),
      side: BorderSide(
        color: selected
            ? color.withValues(alpha: 0.6)
            : (isDark
                ? Colors.white.withValues(alpha: 0.1)
                : Colors.black.withValues(alpha: 0.1)),
      ),
    );
  }
}

class _LogCard extends StatefulWidget {
  final AppLogHive log;
  final String timestamp;
  final bool isDark;
  final Color cardColor;
  final Color borderColor;

  const _LogCard({
    required this.log,
    required this.timestamp,
    required this.isDark,
    required this.cardColor,
    required this.borderColor,
  });

  @override
  State<_LogCard> createState() => _LogCardState();
}

class _LogCardState extends State<_LogCard> {
  bool _expanded = false;

  Color get _levelColor {
    switch (widget.log.level) {
      case LogLevelHive.error:
        return Colors.redAccent;
      case LogLevelHive.warning:
        return Colors.amber;
      case LogLevelHive.info:
        return AppTheme.primaryGreen;
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasStack =
        widget.log.stackTrace != null && widget.log.stackTrace!.isNotEmpty;
    final levelColor = _levelColor;

    return Material(
      color: widget.cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: widget.borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: hasStack ? () => setState(() => _expanded = !_expanded) : null,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: levelColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      widget.log.level.name.toUpperCase(),
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: levelColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    widget.timestamp,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: widget.isDark ? Colors.white54 : Colors.black54,
                    ),
                  ),
                  if (widget.log.route != null &&
                      widget.log.route!.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.log.route!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color:
                              widget.isDark ? Colors.white38 : Colors.black45,
                        ),
                      ),
                    ),
                  ] else
                    const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Copy entry',
                    onPressed: () {
                      final text =
                          '[${widget.log.level.name.toUpperCase()}] ${widget.timestamp}\n'
                          '${widget.log.message}'
                          '${hasStack ? '\n${widget.log.stackTrace}' : ''}';
                      Clipboard.setData(ClipboardData(text: text));
                      AppToast.show(context, 'Log entry copied');
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SelectableText(
                widget.log.message,
                style: TextStyle(
                  fontSize: 13,
                  color: widget.isDark ? Colors.white : Colors.black87,
                  height: 1.35,
                ),
              ),
              if (hasStack) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text(
                      _expanded ? 'Hide stack trace' : 'Show stack trace',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.primaryGreen,
                      ),
                    ),
                    Icon(
                      _expanded
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 16,
                      color: AppTheme.primaryGreen,
                    ),
                  ],
                ),
                if (_expanded) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: widget.isDark
                          ? Colors.black.withValues(alpha: 0.35)
                          : Colors.black.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: SelectableText(
                      widget.log.stackTrace!,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        color: widget.isDark ? Colors.white70 : Colors.black87,
                      ),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

