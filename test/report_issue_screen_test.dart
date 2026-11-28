import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/profile/report_issue.dart';

class _PhotoPicker extends FilePicker {
  _PhotoPicker(this.file);
  final File file;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    expect(type, FileType.image);
    expect(allowMultiple, isFalse);
    return FilePickerResult([
      PlatformFile(name: 'screenshot.png', size: 73, path: file.path),
    ]);
  }
}

void main() {
  testWidgets(
    'a selected screenshot is previewed and removable on a narrow screen',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 700);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final temp = Directory.systemTemp.createTempSync('koop-issue-ui-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final photo = File('${temp.path}/screenshot.png')
        ..writeAsBytesSync(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAIAAAAmkwkpAAAAEElEQVR4nGNIyGuAIwbiOAAd'
            'EhTheEnmewAAAABJRU5ErkJggg==',
          ),
        );
      FilePicker.platform = _PhotoPicker(photo);

      await tester.pumpWidget(
        MaterialApp(
          builder: (c, child) => MediaQuery(
            data: MediaQuery.of(
              c,
            ).copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
          home: const ReportIssueScreen(),
        ),
      );
      await tester.runAsync(() async {
        await tester.tap(find.text('Attach a photo'));
        for (var attempt = 0; attempt < 50; attempt++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
          if (find.text('Remove photo').evaluate().isNotEmpty) break;
        }
      });
      await tester.pumpAndSettle();
      final remove = find.text('Remove photo');
      expect(remove, findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
      await tester.ensureVisible(remove);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsNothing);
      expect(find.text('Save to Google Drive'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
