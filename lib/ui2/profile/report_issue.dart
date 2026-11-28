import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:uuid/uuid.dart';

import '../../cloud/cloud_sync.dart';
import '../../cloud/issue_report.dart';
import '../ui2.dart';
import 'data.dart';
import 'profile.dart' show goto;

class ReportIssueScreen extends StatefulWidget {
  const ReportIssueScreen({super.key});

  @override
  State<ReportIssueScreen> createState() => _ReportIssueScreenState();
}

class _ReportIssueScreenState extends State<ReportIssueScreen> {
  final _description = TextEditingController();
  final _cloud = CloudSync.instance;
  Uint8List? _photo;
  String? _id, _attemptAccount, _error;
  Uri? _receipt;
  bool _picking = false, _sending = false, _copied = false;

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final files = await FilePicker.platform.pickFiles(type: FileType.image);
      if (files == null || !mounted) return;
      final path = files.files.single.path;
      if (path == null) {
        throw const IssueReportException('Couldn’t open that photo.');
      }
      final photo = await _readPhoto(path);
      if (mounted) {
        setState(() {
          _photo = photo;
          _id = null;
        });
      }
    } on IssueReportException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Couldn’t open that photo. Try a PNG or JPEG.');
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _send(String account) async {
    if (_sending || _picking) return;
    FocusScope.of(context).unfocus();
    if (_attemptAccount != account) _id = null;
    _attemptAccount = account;
    final id = _id ??= const Uuid().v4();
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final receipt = await _cloud.saveIssueReport(
        account: account,
        id: id,
        description: _description.text,
        photoPng: _photo,
      );
      if (mounted) setState(() => _receipt = receipt);
    } on IssueReportException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _copyLink(Uri link) async {
    await Clipboard.setData(ClipboardData(text: link.toString()));
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final p = P.of(context);
    final locked = _sending || _picking;
    return PopScope(
      canPop: !locked,
      child: Scaffold(
        backgroundColor: p.bg,
        body: SafeArea(
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: S.x4),
                child: NavBar('Report an issue'),
              ),
              Expanded(
                child: ListenableBuilder(
                  listenable: _cloud,
                  builder: (context, _) {
                    final account = _cloud.on ? _cloud.email : null;
                    final receipt = _receipt;
                    final photo = _photo;
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(
                        S.x4,
                        S.x4,
                        S.x4,
                        S.x8,
                      ),
                      children: [
                        if (receipt != null) ...[
                          Text(
                            'Saved to Google Drive',
                            style: F.body.copyWith(color: p.ink),
                          ),
                          const SizedBox(height: S.x2),
                          Text(
                            'You can ask Codex to check your latest Koop issue report or paste this private link into your chat.',
                            style: F.body.copyWith(color: p.ink2),
                          ),
                          const SizedBox(height: S.x4),
                          OutlinedButton.icon(
                            onPressed: () => _copyLink(receipt),
                            icon: const Icon(LucideIcons.copy),
                            label: Text(
                              _copied ? 'Link copied' : 'Copy report link',
                            ),
                          ),
                        ] else ...[
                          Text(
                            'Describe what happened. Include the date and what you expected to see.',
                            style: F.body.copyWith(color: p.ink2),
                          ),
                          const SizedBox(height: S.x4),
                          TextField(
                            controller: _description,
                            enabled: !locked,
                            minLines: 4,
                            maxLines: 8,
                            maxLength: kIssueDescriptionLimit,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: const InputDecoration(
                              labelText: 'What went wrong?',
                              alignLabelWithHint: true,
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (_) => setState(() => _id = null),
                          ),
                          if (photo != null) ...[
                            const SizedBox(height: S.x2),
                            ClipRRect(
                              borderRadius: R.rMd,
                              child: Image.memory(
                                photo,
                                height: 150,
                                fit: BoxFit.contain,
                                cacheWidth: 480,
                                semanticLabel: 'Attached photo',
                              ),
                            ),
                            TextButton(
                              onPressed: locked
                                  ? null
                                  : () {
                                      setState(() {
                                        _photo = null;
                                        _id = null;
                                        _error = null;
                                      });
                                    },
                              child: const Text('Remove photo'),
                            ),
                          ],
                          OutlinedButton.icon(
                            onPressed: locked ? null : _pickPhoto,
                            icon: const Icon(LucideIcons.image),
                            label: Text(
                              _picking
                                  ? 'Opening photo…'
                                  : photo == null
                                  ? 'Attach a photo'
                                  : 'Replace photo',
                            ),
                          ),
                          const SizedBox(height: S.x4),
                          Text(
                            'Your description, selected photo and app version will be readable in your private Google Drive, under Koop → Issue reports.',
                            style: F.cap.copyWith(color: p.ink2),
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: S.x3),
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                _error!,
                                style: F.cap.copyWith(color: p.on(C.red)),
                              ),
                            ),
                          ],
                          const SizedBox(height: S.x4),
                          if (account == null)
                            OutlinedButton(
                              onPressed: locked
                                  ? null
                                  : () => goto(context, const DataScreen()),
                              child: const Text('Connect Google in Koop Cloud'),
                            )
                          else ...[
                            Text(account, style: F.cap.copyWith(color: p.ink2)),
                            const SizedBox(height: S.x2),
                            FilledButton(
                              onPressed:
                                  locked || _description.text.trim().isEmpty
                                  ? null
                                  : () => _send(account),
                              child: Text(
                                _sending
                                    ? 'Saving report…'
                                    : 'Save to Google Drive',
                              ),
                            ),
                          ],
                        ],
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// A bounded PNG is previewable in Drive and drops photo metadata such as GPS.
Future<Uint8List> _readPhoto(String path) async {
  if (await File(path).length() > kIssuePhotoBytes) {
    throw const IssueReportException('Choose a photo smaller than 10 MB.');
  }
  final buffer = await ui.ImmutableBuffer.fromFilePath(path);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      const maxSide = 2048;
      final scale = math.min(
        1.0,
        maxSide / math.max(descriptor.width, descriptor.height),
      );
      final codec = await descriptor.instantiateCodec(
        targetWidth: math.max(1, (descriptor.width * scale).round()),
        targetHeight: math.max(1, (descriptor.height * scale).round()),
      );
      try {
        final frame = await codec.getNextFrame();
        try {
          final data = await frame.image.toByteData(
            format: ui.ImageByteFormat.png,
          );
          if (data == null || data.lengthInBytes > kIssuePhotoBytes) {
            throw const IssueReportException(
              'This photo is too large. Choose a smaller one.',
            );
          }
          return data.buffer.asUint8List(
            data.offsetInBytes,
            data.lengthInBytes,
          );
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
}
