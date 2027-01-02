import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'repo.dart';
import 'ui.dart';

class _SiteField {
  _SiteField(this.key, this.original, this.controller);

  final String key;
  final dynamic original;
  final TextEditingController controller;
}

class _ProjectRow {
  _ProjectRow(this.original) {
    href = TextEditingController(text: '${original['href'] ?? ''}');
    showStars = original['showStars'] != false;
  }

  final Map<String, dynamic> original;
  late final TextEditingController href;
  late bool showStars;

  void dispose() => href.dispose();
}

class _StackRow {
  _StackRow(String group, String items)
    : group = TextEditingController(text: group),
      items = TextEditingController(text: items);

  final TextEditingController group;
  final TextEditingController items;

  void dispose() {
    group.dispose();
    items.dispose();
  }
}

class _ExpRow {
  _ExpRow({
    required String start,
    required String end,
    required this.present,
    required String role,
    required String org,
  }) : start = TextEditingController(text: start),
       end = TextEditingController(text: end),
       role = TextEditingController(text: role),
       org = TextEditingController(text: org);

  factory _ExpRow.fromMap(Map<dynamic, dynamic> map) {
    final period = '${map['period'] ?? ''}';
    final parts = period.contains('—')
        ? period.split('—').map((e) => e.trim()).toList()
        : <String>[period.trim()];
    final start = parts.isNotEmpty ? parts.first : '';
    final end = parts.length > 1 ? parts[1] : '';
    final present = end.isEmpty || end == '至今';
    return _ExpRow(
      start: start,
      end: present ? '' : end,
      present: present,
      role: '${map['role'] ?? ''}',
      org: '${map['org'] ?? ''}',
    );
  }

  final TextEditingController start;
  final TextEditingController end;
  bool present;
  final TextEditingController role;
  final TextEditingController org;

  String get period {
    final s = start.text.trim();
    final e = end.text.trim();
    if (present) return s.isEmpty ? '至今' : '$s — 至今';
    if (e.isEmpty) return s;
    return s.isEmpty ? e : '$s — $e';
  }

  void dispose() {
    start.dispose();
    end.dispose();
    role.dispose();
    org.dispose();
  }
}

class SiteView extends StatefulWidget {
  const SiteView({
    super.key,
    required this.repo,
    required this.onToast,
    required this.onChanged,
  });

  final BlogRepo repo;
  final ValueChanged<String> onToast;
  final VoidCallback onChanged;

  @override
  State<SiteView> createState() => SiteViewState();
}

class SiteViewState extends State<SiteView> {
  final List<_SiteField> _siteFields = [];
  final List<_ProjectRow> _projects = [];
  final List<_StackRow> _stack = [];
  final List<_ExpRow> _exps = [];
  Map<String, dynamic> _aboutExtra = <String, dynamic>{};
  bool _loaded = false;
  List<Object> _last = [];
  List<Object> get _values => [
    for (final field in _siteFields) field.controller.text,
    for (final project in _projects) ...[project.href.text, project.showStars],
    for (final stack in _stack) ...[stack.group.text, stack.items.text],
    for (final e in _exps) ...[
      e.start.text,
      e.end.text,
      e.role.text,
      e.org.text,
      e.present,
    ],
  ];
  bool get dirty => !listEquals(_last, _values);

  @override
  void initState() {
    super.initState();
    _load();
    _last = _values;
  }

  void _load() {
    try {
      final site = widget.repo.readConfig('site');
      if (site is Map) {
        site.forEach((key, value) {
          _siteFields.add(
            _SiteField(
              '$key',
              value,
              TextEditingController(text: value?.toString() ?? ''),
            ),
          );
        });
      }

      final projects = widget.repo.readConfig('projects');
      if (projects is List) {
        for (final item in projects) {
          if (item is Map) {
            _projects.add(_ProjectRow(item.map((k, v) => MapEntry('$k', v))));
          }
        }
      }

      final about = widget.repo.readConfig('about');
      if (about is Map) {
        _aboutExtra = about.map((k, v) => MapEntry('$k', v));
        final stack = about['stack'];
        if (stack is List) {
          for (final row in stack) {
            if (row is Map) {
              _stack.add(
                _StackRow('${row['group'] ?? ''}', '${row['items'] ?? ''}'),
              );
            }
          }
        }
        final experience = about['experience'];
        if (experience is List) {
          for (final row in experience) {
            if (row is Map) _exps.add(_ExpRow.fromMap(row));
          }
        }
      }
      _loaded = true;
    } catch (e) {
      _loaded = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onToast('配置读取失败：$e');
      });
    }
  }

  @override
  void dispose() {
    for (final f in _siteFields) {
      f.controller.dispose();
    }
    for (final p in _projects) {
      p.dispose();
    }
    for (final s in _stack) {
      s.dispose();
    }
    for (final e in _exps) {
      e.dispose();
    }
    super.dispose();
  }

  Future<void> _saveAll() async {
    try {
      final site = <String, dynamic>{};
      for (final field in _siteFields) {
        final text = field.controller.text;
        // 原值不是字符串时，未改动则保留原类型
        site[field.key] =
            (field.original is String ||
                field.original == null ||
                field.original.toString() != text)
            ? text
            : field.original;
      }
      widget.repo.writeConfig('site', site);

      final projects = _projects
          .map((row) {
            final map = Map<String, dynamic>.from(row.original);
            map['href'] = row.href.text.trim();
            map['showStars'] = row.showStars;
            return map;
          })
          .where((map) => '${map['href']}'.isNotEmpty)
          .toList();
      widget.repo.writeConfig('projects', projects);

      final about = Map<String, dynamic>.from(_aboutExtra);
      about['stack'] = _stack
          .map(
            (row) => {
              'group': row.group.text.trim(),
              'items': row.items.text.trim(),
            },
          )
          .toList();
      about['experience'] = _exps
          .map(
            (row) => {
              'period': row.period,
              'role': row.role.text.trim(),
              'org': row.org.text.trim(),
            },
          )
          .toList();
      widget.repo.writeConfig('about', about);

      _last = _values;
      widget.onToast('全部已保存');
      widget.onChanged();
    } catch (e) {
      widget.onToast('保存失败：$e');
    }
  }

  int _page = 0;
  static const _pages = ['基本信息', '项目展示', '技术栈', '工作经历'];
  static const _icons = [
    Icons.language,
    Icons.dashboard_outlined,
    Icons.code,
    Icons.work_outline,
  ];
  static const _labels = {
    'title': '博客标题',
    'description': '站点描述',
    'url': '站点地址',
    'name': '显示名称',
    'handle': '用户名',
    'bio': '个人简介',
    'tagline': '签名',
    'email': '邮箱',
    'github': 'GitHub',
  };

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const Center(child: CircularProgressIndicator());
    return LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxWidth < 960;
        final narrow = box.maxWidth < 720;
        return Row(
          children: [
            if (!narrow)
              Ink(
                width: compact ? 178 : 272,
                decoration: BoxDecoration(
                  color: context.tone.bg,
                  border: Border(right: BorderSide(color: context.tone.border)),
                ),
                child: ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    for (var i = 0; i < _pages.length; i++)
                      ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        selected: _page == i,
                        selectedTileColor: context.tone.selected,
                        leading: Icon(_icons[i], size: 19),
                        title: Text(
                          _pages[i],
                          style: sans(
                            size: 14,
                            color: i == _page
                                ? context.tone.primary
                                : context.tone.fg,
                          ),
                        ),
                        onTap: () => setState(() => _page = i),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: narrow ? 12 : 24,
                      vertical: box.maxHeight < 520 ? 4 : 12,
                    ),
                    child: Row(
                      children: [
                        if (narrow)
                          Expanded(
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<int>(
                                isExpanded: true,
                                value: _page,
                                items: [
                                  for (var i = 0; i < _pages.length; i++)
                                    DropdownMenuItem(
                                      value: i,
                                      child: Text(
                                        _pages[i],
                                        style: sans(
                                          size: 16,
                                          weight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                ],
                                onChanged: (v) {
                                  if (v != null) setState(() => _page = v);
                                },
                              ),
                            ),
                          )
                        else
                          Expanded(
                            child: Text(
                              _pages[_page],
                              style: sans(size: 20, weight: FontWeight.w600),
                            ),
                          ),
                        FilledButton(
                          onPressed: _saveAll,
                          style: FilledButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(7),
                            ),
                          ),
                          child: const Text('保存全部'),
                        ),
                      ],
                    ),
                  ),
                  const Divider(),
                  Expanded(
                    child: SingleChildScrollView(
                      key: ValueKey(_page),
                      padding: EdgeInsets.all(compact ? 16 : 32),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1000),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (_page == 0) ...[
                                      for (final key in {
                                        ..._labels.keys,
                                        ..._siteFields.map((f) => f.key),
                                      })
                                        for (final field in _siteFields.where(
                                          (f) => f.key == key,
                                        ))
                                          _siteFieldRow(field),
                                      if (box.maxWidth < 1080) _preview(),
                                    ],
                                    if (_page == 1) ...[
                                      ..._projects.asMap().entries.map(
                                        (e) => _projectRow(e.key, e.value),
                                      ),
                                      const SizedBox(height: 8),
                                      _addButton('+ 添加项目', () {
                                        setState(
                                          () => _projects.add(
                                            _ProjectRow(<String, dynamic>{
                                              'href': '',
                                              'name': '',
                                              'description': '',
                                              'meta': '',
                                            }),
                                          ),
                                        );
                                      }),
                                    ],
                                    if (_page == 2) ...[
                                      ..._stack.asMap().entries.map(
                                        (e) => _stackRow(e.key, e.value),
                                      ),
                                      const SizedBox(height: 8),
                                      _addButton('+ 添加分组', () {
                                        setState(
                                          () => _stack.add(_StackRow('', '')),
                                        );
                                      }),
                                    ],
                                    if (_page == 3) ...[
                                      ..._exps.asMap().entries.map(
                                        (e) => _expRow(e.key, e.value),
                                      ),
                                      const SizedBox(height: 8),
                                      _addButton('+ 添加经历', () {
                                        setState(
                                          () => _exps.add(
                                            _ExpRow(
                                              start: '',
                                              end: '',
                                              present: true,
                                              role: '',
                                              org: '',
                                            ),
                                          ),
                                        );
                                      }),
                                    ],
                                  ],
                                ),
                              ),
                              if (_page == 0 && box.maxWidth >= 1080) ...[
                                const SizedBox(width: 40),
                                SizedBox(width: 300, child: _preview()),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _preview() => ListenableBuilder(
    listenable: Listenable.merge(_siteFields.map((f) => f.controller)),
    builder: (context, child) {
      final values = {
        for (final field in _siteFields) field.key: field.controller.text,
      };
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: context.tone.bg,
          border: Border.all(color: context.tone.border),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('资料预览', style: sans(size: 13, color: context.tone.mutedFg)),
            const SizedBox(height: 24),
            Row(
              children: [
                Image.asset('assets/icon.png', width: 36, height: 36),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    [
                      values['name'],
                      values['handle'],
                    ].whereType<String>().join('  @'),
                    style: sans(weight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Text(
              values['bio'] ?? '',
              style: sans(size: 18, weight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            Text(values['tagline'] ?? ''),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Divider(),
            ),
            Text(values['title'] ?? '', style: sans(weight: FontWeight.w600)),
            Text(
              values['description'] ?? '',
              style: sans(color: context.tone.mutedFg),
            ),
          ],
        ),
      );
    },
  );

  Widget _addButton(String label, VoidCallback onTap) {
    return Align(
      alignment: Alignment.centerLeft,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            border: Border.all(color: context.tone.border),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(label, style: sans(size: 12, color: context.tone.fg)),
        ),
      ),
    );
  }

  Widget _siteFieldRow(_SiteField field) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _labels[field.key] ?? field.key,
            style: sans(size: 13, color: context.tone.mutedFg),
          ),
          const SizedBox(height: 4),
          TextField(controller: field.controller, style: sans(size: 14)),
        ],
      ),
    );
  }

  Widget _removeButton(VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Text('×', style: sans(size: 15, color: context.tone.danger)),
      ),
    );
  }

  Widget _projectRow(int index, _ProjectRow row) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        border: Border.all(color: context.tone.border),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: row.href,
              style: sans(size: 12.5),
              decoration: const InputDecoration(
                hintText: 'https://github.com/user/repo',
              ),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            height: 30,
            child: Row(
              children: [
                Checkbox(
                  value: row.showStars,
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: (v) => setState(() => row.showStars = v ?? false),
                ),
                Text(
                  '显示 Star',
                  style: sans(size: 11, color: context.tone.mutedFg),
                ),
              ],
            ),
          ),
          _removeButton(() {
            setState(() {
              final removed = _projects.removeAt(index);
              removed.dispose();
            });
          }),
        ],
      ),
    );
  }

  Widget _stackRow(int index, _StackRow row) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          SizedBox(
            width: 140,
            child: TextField(
              controller: row.group,
              style: sans(size: 12.5),
              decoration: const InputDecoration(hintText: '分组'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: row.items,
              style: sans(size: 12.5),
              decoration: const InputDecoration(hintText: '内容'),
            ),
          ),
          _removeButton(() {
            setState(() {
              final removed = _stack.removeAt(index);
              removed.dispose();
            });
          }),
        ],
      ),
    );
  }

  Widget _expRow(int index, _ExpRow row) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        border: Border.all(color: context.tone.border),
        borderRadius: BorderRadius.circular(6),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final date = Row(
            children: [
              for (final (pos, field) in [row.start, row.end].indexed) ...[
                if (pos == 1)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 5),
                    child: Text('—'),
                  ),
                Expanded(
                  child: TextField(
                    controller: field,
                    enabled: pos == 0 || !row.present,
                    style: sans(size: 12.5),
                    decoration: InputDecoration(
                      hintText: pos == 0 ? '2022-07' : '2026-09',
                    ),
                  ),
                ),
              ],
              Checkbox(
                value: row.present,
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onChanged: (v) => setState(() => row.present = v ?? false),
              ),
              Text('至今', style: sans(size: 12, color: context.tone.mutedFg)),
            ],
          );
          final role = Row(
            children: [
              Expanded(
                child: TextField(
                  controller: row.role,
                  style: sans(size: 13),
                  decoration: const InputDecoration(hintText: '职位'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: row.org,
                  style: sans(size: 13),
                  decoration: const InputDecoration(hintText: '公司'),
                ),
              ),
              _removeButton(
                () => setState(() => _exps.removeAt(index).dispose()),
              ),
            ],
          );
          if (box.maxWidth < 570) {
            return Column(children: [date, const SizedBox(height: 10), role]);
          }
          return Row(
            children: [
              SizedBox(width: 300, child: date),
              const SizedBox(width: 12),
              Expanded(child: role),
            ],
          );
        },
      ),
    );
  }
}
