import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// 运行 git 并保留原始 stdout，便于解析 `-z` 清单或 `check-ignore -v`。
ProcessResult _git(List<String> args) => Process.runSync(
  'git',
  args,
  workingDirectory: _repoRoot,
  stdoutEncoding: utf8,
  stderrEncoding: utf8,
);

final String _appDir = Directory.current.absolute.path;
final String _repoRoot = p.normalize(p.join(_appDir, '..'));
final String _gradlePath = p.join(_appDir, 'android', 'app', 'build.gradle.kts');

String _squeeze(String source) =>
    source.replaceAll(RegExp(r'\s+'), ' ').trim();

List<String> _trackedFiles() {
  final result = _git(<String>['ls-files', '-z']);
  expect(
    result.exitCode,
    0,
    reason: 'git ls-files 失败：${result.stderr}',
  );
  return (result.stdout as String)
      .split('\x00')
      .where((String path) => path.isNotEmpty)
      .toList(growable: false);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('D3 正式签名发布准备：只读核对与配置守卫', () {
    test('D3-01 Git 跟踪/状态无签名或口令文件；本机 key.properties 被忽略且 keystore 在仓库外', () {
      final tracked = _trackedFiles();
      expect(tracked, contains('app/android/app/build.gradle.kts'));

      final forbiddenName = RegExp(
        r'^(?:key\.properties|.*\.(?:jks|keystore|p12)|.*口令.*)$',
        caseSensitive: false,
      );
      final trackedSensitive = tracked
          .where((String path) => forbiddenName.hasMatch(p.basename(path)))
          .toList(growable: false);
      expect(
        trackedSensitive,
        isEmpty,
        reason: 'Git 跟踪清单中出现签名配置或密钥容器（只列路径）：$trackedSensitive',
      );

      // 工作区未跟踪文件（含本机配置）也不得露到 status；被忽略的 key.properties 不会出现。
      final status = _git(<String>[
        'status',
        '--porcelain=v1',
        '-z',
        '--untracked-files=all',
      ]);
      expect(status.exitCode, 0, reason: 'git status 失败：${status.stderr}');
      final statusRecords = (status.stdout as String)
          .split('\x00')
          .where((String record) => record.isNotEmpty);
      final statusSensitive = <String>[];
      for (final record in statusRecords) {
        final path = record.length > 3 ? record.substring(3) : record;
        if (forbiddenName.hasMatch(p.basename(path))) statusSensitive.add(path);
      }
      expect(
        statusSensitive,
        isEmpty,
        reason: 'git status 出现签名配置/密钥/口令文件（只列路径）：$statusSensitive',
      );

      final androidDir = Directory(p.join(_appDir, 'android'));
      expect(androidDir.existsSync(), isTrue);
      final localContainers = <String>[];
      final localKeyProperties = <String>[];
      for (final entity in androidDir.listSync(recursive: true, followLinks: false)) {
        if (entity is! File) continue;
        final relative = p.relative(entity.path, from: androidDir.path);
        final parts = p.split(relative);
        if (parts.any(
          (String part) => part == 'build' || part == '.gradle' || part == '.cxx',
        )) {
          continue;
        }
        final name = p.basename(entity.path);
        if (name == 'key.properties') {
          localKeyProperties.add(relative);
        } else if (forbiddenName.hasMatch(name)) {
          localContainers.add(relative);
        }
      }
      expect(
        localContainers,
        isEmpty,
        reason: 'keystore/口令文件必须放在仓库外，android 下不得出现（只列相对路径）：$localContainers',
      );

      // 本机 key.properties 允许存在，但必须命中忽略、未被跟踪、不在 status 中。
      if (localKeyProperties.isNotEmpty) {
        final keyProps = _git(<String>[
          'check-ignore',
          '-v',
          '--',
          'app/android/key.properties',
        ]);
        expect(
          keyProps.exitCode,
          0,
          reason: 'android/key.properties 必须命中忽略规则，而不是被工作区追踪',
        );
        expect(
          keyProps.stdout as String,
          contains('app/android/.gitignore:12:key.properties'),
        );
        final trackedKey = _git(<String>[
          'ls-files',
          '--error-unmatch',
          '--',
          'app/android/key.properties',
        ]);
        expect(trackedKey.exitCode, isNot(0), reason: 'android/key.properties 不得被 Git 跟踪');
      }

      // key.properties 存在时只取 storeFile（其余口令字段不读不输出），确认指向仓库外的正式 keystore。
      final keyPropsFile = File(p.join(_appDir, 'android', 'key.properties'));
      if (keyPropsFile.existsSync()) {
        String? storeFileValue;
        for (final line in keyPropsFile.readAsLinesSync()) {
          final trimmed = line.trim();
          if (trimmed.isEmpty || trimmed.startsWith('#') || trimmed.startsWith('!')) continue;
          final eq = trimmed.indexOf('=');
          if (eq <= 0) continue;
          if (trimmed.substring(0, eq).trim() == 'storeFile') {
            storeFileValue = trimmed.substring(eq + 1).trim();
            break;
          }
        }
        expect(storeFileValue, isNotNull, reason: '本机 key.properties 缺少 storeFile');
        final storePath = p.normalize(
          _unescapeProperties(storeFileValue!),
        );
        final resolved = p.isAbsolute(storePath)
            ? storePath
            : p.normalize(p.join(p.join(_appDir, 'android'), storePath));
        final repoRoot = p.normalize(_repoRoot);
        expect(
          p.isWithin(repoRoot, resolved),
          isFalse,
          reason: 'storeFile 必须指向仓库外的正式 keystore 文件',
        );
        expect(
          File(resolved).existsSync(),
          isTrue,
          reason: 'storeFile 指向的 keystore 文件不存在',
        );
        expect(
          p.extension(resolved).toLowerCase(),
          anyOf('.jks', '.keystore', '.p12'),
          reason: 'storeFile 应指向 keystore 容器',
        );
      }
    });

    test('D3-01 跟踪内容无 PEM 私钥；项目 Android 源码不硬编码签名口令', () {
      final tracked = _trackedFiles();
      final privateKeyHeader = RegExp(
        r'-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----',
      );
      final pemHits = <String>[];
      for (final relative in tracked) {
        final file = File(p.join(_repoRoot, relative));
        if (!file.existsSync()) continue;
        final bytes = file.readAsBytesSync();
        // 私钥头是 ASCII；含 NUL 的二进制不作为文本扫描，容器文件由文件名规则拦。
        if (bytes.contains(0)) continue;
        final text = latin1.decode(bytes);
        if (privateKeyHeader.hasMatch(text)) pemHits.add(relative);
      }
      expect(
        pemHits,
        isEmpty,
        reason: '跟踪文件命中疑似 PEM 私钥头（只列路径，不输出内容）：$pemHits',
      );

      final sourceExtensions = <String>{
        '.kts',
        '.gradle',
        '.properties',
        '.dart',
        '.kt',
        '.java',
      };
      final quotedCredential = RegExp(
        r'''\b(?:storePassword|keyPassword)\s*[=:]\s*["'][^"'\r\n]+["']''',
      );
      final propertyCredential = RegExp(
        r'^\s*(?:storePassword|keyPassword)\s*[=:]\s*\S+',
        caseSensitive: false,
      );
      final hardCodedHits = <String>[];
      for (final relative in tracked) {
        if (!relative.startsWith('app/android/')) continue;
        final ext = p.extension(relative).toLowerCase();
        if (!sourceExtensions.contains(ext)) continue;
        final file = File(p.join(_repoRoot, relative));
        if (!file.existsSync()) continue;
        final text = file.readAsStringSync();
        final quotedHit = ext != '.properties' && quotedCredential.hasMatch(text);
        final propertyHit =
            ext == '.properties' && propertyCredential.hasMatch(text);
        if (quotedHit || propertyHit) hardCodedHits.add(relative);
      }
      expect(
        hardCodedHits,
        isEmpty,
        reason: '项目 Android 源码疑似写死签名口令（只列路径，不输出值）：$hardCodedHits',
      );
    });

    test('D3-02 key.properties、jks、keystore 都被 android/.gitignore 明确命中', () {
      const targets = <String>[
        'app/android/key.properties',
        'app/android/app/release-upload.jks',
        'app/android/app/release-upload.keystore',
      ];
      final result = _git(<String>['check-ignore', '-v', '--', ...targets]);
      expect(
        result.exitCode,
        0,
        reason: 'check-ignore 未命中全部签名隐私路径：${result.stderr}',
      );
      final lines = const LineSplitter()
          .convert(result.stdout as String)
          .where((String line) => line.isNotEmpty)
          .toList(growable: false);
      expect(lines.length, targets.length);

      const expectedRule = <String, String>{
        'app/android/key.properties':
            'app/android/.gitignore:12:key.properties',
        'app/android/app/release-upload.jks':
            'app/android/.gitignore:14:**/*.jks',
        'app/android/app/release-upload.keystore':
            'app/android/.gitignore:13:**/*.keystore',
      };
      for (final target in targets) {
        final matched = lines.any(
          (String line) => line == '${expectedRule[target]}\t$target',
        );
        expect(
          matched,
          isTrue,
          reason: '$target 没有命中预期的 android/.gitignore 规则',
        );
      }
    });

    test('D3-03 build.gradle.kts 从 rootProject 的 key.properties 读取并只在齐全时建 release 配置', () {
      final file = File(_gradlePath);
      expect(file.existsSync(), isTrue);
      final source = file.readAsStringSync();
      final code = _squeeze(source);

      expect(
        source,
        contains('val signingPropertiesFile = rootProject.projectDir.resolve("key.properties")'),
      );
      expect(
        code,
        contains('FileInputStream(signingPropertiesFile).use { signingProperties.load(it) }'),
      );
      expect(
        code,
        contains(
          'val requiredSigningKeys = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")',
        ),
      );
      expect(
        code,
        contains('val configuredStoreFile = signingProperties.getProperty("storeFile")'),
      );
      expect(
        code,
        contains('?.let { rootProject.projectDir.resolve(it) }'),
      );
      expect(
        code,
        contains(
          'val hasCompleteReleaseSigning = signingPropertiesFile.isFile && missingSigningKeys.isEmpty() && configuredStoreFile != null && configuredStoreFile.isFile',
        ),
      );

      final releaseConfig = RegExp(
        r'create\("release"\)\s*\{([\s\S]*?)\}',
      ).firstMatch(source)?.group(1);
      expect(releaseConfig, isNotNull, reason: '未找到 create("release") 配置块');
      final configBody = _squeeze(releaseConfig!);
      expect(configBody, contains('storeFile = configuredStoreFile'));
      expect(
        configBody,
        contains('storePassword = signingProperties.getProperty("storePassword")'),
      );
      expect(
        configBody,
        contains('keyAlias = signingProperties.getProperty("keyAlias").trim()'),
      );
      expect(
        configBody,
        contains('keyPassword = signingProperties.getProperty("keyPassword")'),
      );

      final buildTypes = RegExp(
        r'buildTypes\s*\{\s*release\s*\{([\s\S]*?)\n\s{8}\}',
      ).firstMatch(source)?.group(1);
      expect(buildTypes, isNotNull, reason: '未找到 buildTypes.release 配置块');
      final releaseBody = _squeeze(buildTypes!);
      expect(releaseBody, contains('if (hasCompleteReleaseSigning)'));
      expect(
        releaseBody,
        contains('signingConfig = signingConfigs.getByName("release")'),
      );
      expect(
        RegExp(r'getByName\(\s*"debug"\s*\)').hasMatch(buildTypes),
        isFalse,
        reason: 'release 配置块不得引用 debug signingConfig',
      );
    });

    test('D3-04 源码守卫：仅 release 缺配置时抛 GradleException，debug 直接放行且无回退', () {
      final source = File(_gradlePath).readAsStringSync();
      final code = _squeeze(source);

      expect(code, contains('gradle.taskGraph.whenReady {'));
      expect(
        code,
        contains(
          'val buildingRelease = allTasks.any { it.name.contains("Release", ignoreCase = true) }',
        ),
      );
      expect(code, contains('if (!buildingRelease) return@whenReady'));
      expect(code, contains('if (!signingPropertiesFile.isFile)'));
      expect(code, contains('throw GradleException('));
      expect(
        code,
        contains('缺少 android/key.properties：release 包必须用正式签名，不会退回 debug 签名。'),
      );
      expect(
        code,
        contains(r'"android/key.properties 缺少 ${missingSigningKeys.joinToString("、")}，"'),
      );
      expect(
        code,
        contains('"正式签名不完整，release 构建已中止。"'),
      );
      expect(
        code,
        contains('android/key.properties 里的 storeFile 指向的 keystore 不存在；'),
      );
      expect(
        code,
        contains('"正式签名配置不可用，release 构建已中止。"'),
      );
      expect(code, contains('configuredStoreFile == null || !configuredStoreFile.isFile'));

      // 三元条件必须是否表达式；若整个条件为 false 也不得静默回退 debug。
      final hasDebugFallback = RegExp(
        r'(?:if\s*\(\s*hasCompleteReleaseSigning\s*\)\s*signingConfig\s*=\s*signingConfigs\.getByName\(\s*"release"\s*\)\s*else|signingConfig\s*=\s*[^;\n]*\?\s*[^;\n]*getByName\(\s*"release"\s*\)\s*:\s*[^;\n]*getByName\(\s*"debug"\s*\))',
      ).hasMatch(source);
      expect(hasDebugFallback, isFalse, reason: 'release 构建不得回退 debug 签名');
    });

    test('D3-07 发布说明明确 release SHA-1 与 debug 不同、需单独绑高德，真机前不宣称底图可用', () {
      final doc = File(p.join(_appDir, 'android', '签名发布说明.md')).readAsStringSync();
      expect(doc, contains('release 签名指纹和 debug 不同'));
      expect(doc, contains('release SHA-1'));
      expect(doc, contains('在真机实测之前，不写“正式包底图可用”'));
      // 说明里仍残留「没有生成最终 release keystore」旧句，已记入验收报告待同步项；
      // 新授权后的正式 keystore 存在与否不靠这句旧文档判断。
    });
  });
}

/// 解 Java `.properties` 值里的反斜杠转义（仅路径需要，不接触口令字段）。
String _unescapeProperties(String value) {
  final out = StringBuffer();
  for (var i = 0; i < value.length; i++) {
    final ch = value[i];
    if (ch != r'\' || i + 1 >= value.length) {
      out.write(ch);
      continue;
    }
    final next = value[i + 1];
    if (next == 'u' && i + 5 < value.length) {
      final code = int.tryParse(value.substring(i + 2, i + 6), radix: 16);
      if (code != null) {
        out.writeCharCode(code);
        i += 5;
        continue;
      }
    }
    i++;
    out.write(switch (next) {
      't' => '\t',
      'n' => '\n',
      'r' => '\r',
      _ => next,
    });
  }
  return out.toString();
}
