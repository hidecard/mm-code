import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mm_code/data/github_service.dart';
import 'package:mm_code/data/http_fetch.dart';
import 'package:mm_code/data/npm_service.dart';
import 'package:mm_code/domain/npm_packages.dart';
import 'package:mm_code/domain/sha1.dart';
import 'package:mm_code/domain/terminal.dart';
import 'package:mm_code/domain/zip_reader.dart';
import 'package:mm_code/domain/zip_writer.dart';

void main() {
  group('terminal parsing + file commands', () {
    test('quotes and args', () {
      final cmd = parseTerminalCommand('git commit -m "hello world"')!;
      expect(cmd.name, 'git');
      expect(cmd.args, ['commit', '-m', 'hello world']);
      expect(parseTerminalCommand('  '), isNull);
    });

    test('help lists only wired commands', () {
      for (final name in kTerminalCommands) {
        expect(terminalHelpText(), contains(name));
      }
      expect(unknownCommandText('vim'), contains('help'));
    });

    test('ls/cd/cat over project files', () {
      final files = {
        'main.py': 'print(1)',
        'src/App.jsx': 'x',
        'src/index.css': 'y',
        'package.json': '{}',
      };
      expect(terminalLs(files, ''), ['src/', 'main.py', 'package.json']);
      expect(terminalLs(files, 'src'), ['App.jsx', 'index.css']);
      expect(terminalLs(files, 'nope'), isNull);
      expect(resolveTerminalPath('src', '..'), '');
      expect(resolveTerminalPath('', 'src/../main.py'), 'main.py');
      expect(terminalCat(files, 'main.py'), 'print(1)');
      expect(terminalCat(files, 'missing'), isNull);
      expect(terminalCat({'a.png': 'data:image/png;base64,xx'}, 'a.png'),
          contains('binary'));
    });
  });

  group('npm spec + package.json', () {
    test('parse specs', () {
      expect(parseNpmSpec('dayjs')!.name, 'dayjs');
      expect(parseNpmSpec('dayjs@1.11.13')!.version, '1.11.13');
      expect(parseNpmSpec('@scope/pkg@2.0.0')!.name, '@scope/pkg');
      expect(parseNpmSpec('https://evil.example/x'), isNull);
      expect(parseNpmSpec('../etc'), isNull);
      expect(parseNpmSpec('a b'), isNull);
      expect(npmBundleUrls(parseNpmSpec('dayjs')!).first,
          'https://cdn.jsdelivr.net/npm/dayjs/+esm');
    });

    test('merge + installed + remove', () {
      final json = mergePackageJson(
          '{"name":"x","scripts":{"dev":"vite"}}',
          parseNpmSpec('dayjs@1.11.13')!,
          'proj');
      final decoded = jsonDecode(json) as Map;
      expect(decoded['scripts'], {'dev': 'vite'});
      expect((decoded['dependencies'] as Map)['dayjs'], '^1.11.13');
      final files = {
        'package.json': json,
        'vendor/dayjs.js': 'export default 1;',
      };
      expect(installedNpmPackages(files), {'dayjs': '^1.11.13'});
      final removed = removeFromPackageJson(json, 'dayjs');
      expect((jsonDecode(removed) as Map)['dependencies'], isEmpty);
    });
  });

  group('npm import rewriting', () {
    test('learner imports become registry reads', () {
      final out = applyNpmImports(
        "import dayjs from 'dayjs';\n"
        "import { debounce, throttle as th } from 'lodash-es';\n"
        "import * as ns from 'pkg';\n"
        "import 'side-effect';\n"
        "console.log(dayjs(), debounce, th, ns);",
        {'dayjs': 'export default function dayjs(){return 42;}'},
      );
      expect(out, contains('const __mmNpm = {};'));
      expect(out, contains('__mmNpm["dayjs"] = (function ()'));
      expect(out, contains('const dayjs ='));
      expect(out, contains('const {debounce, throttle: th} ='));
      expect(out, contains('const ns ='));
      expect(out, isNot(contains("from 'dayjs'")));
    });

    test('missing package gives install guidance', () {
      final out = applyNpmImports("import x from 'nope';", const {});
      expect(out, contains('npm install nope'));
    });

    test('vendor exports transform', () {
      final wrapped = wrapVendorBundle(
        'pkg',
        'export const a = 1;\n'
        'const b = 2;\n'
        'export { b as bee };\n'
        'export default function main() {}\n',
      );
      expect(wrapped, contains('__exports.a = a;'));
      expect(wrapped, contains('__exports.bee = b;'));
      expect(wrapped, contains('__exports.default = main;'));
      expect(wrapped, isNot(contains('export ')));
    });

    test('vendor react import reads global', () {
      final wrapped = wrapVendorBundle(
          'lib', "import React from 'react';\nexport const x = React;");
      expect(wrapped, contains('const React = (React).default ?? (React);'));
    });

    test('bundles ordered dependencies first', () {
      final bundles = npmVendorBundles({
        'vendor/a.js': "import {x} from 'b'; export const y = x;",
        'vendor/b.js': 'export const x = 1;',
        'main.js': '',
      });
      expect(bundles.keys.toList(), ['b', 'a']);
    });
  });

  group('npm service (mock CDN)', () {
    test('install downloads bundle + recursive dep', () async {
      final requested = <String>[];
      Future<HttpResult> mock(String method, Uri url,
          {Map<String, String> headers = const {}, String? body}) async {
        requested.add(url.toString());
        final code = url.path.contains('/a/')
            ? "import {x} from 'b'; export const y = x + 1;"
            : 'export const x = 1;';
        return HttpResult(200, utf8.encode(code));
      }

      final outcome = await NpmService(fetcher: mock).install(
        parseNpmSpec('a')!,
        projectFiles: const {},
        projectName: 'proj',
      );
      expect(outcome.installedNames, ['a', 'b']);
      expect(outcome.filesToWrite.keys,
          containsAll(['vendor/a.js', 'vendor/b.js', 'package.json']));
      expect(requested.first, contains('cdn.jsdelivr.net/npm/a/+esm'));
    });

    test('404 is a real error', () async {
      Future<HttpResult> mock(String method, Uri url,
              {Map<String, String> headers = const {}, String? body}) async =>
          HttpResult(404, utf8.encode('not found'));
      expect(
        () => NpmService(fetcher: mock).install(parseNpmSpec('nope')!,
            projectFiles: const {}, projectName: 'p'),
        throwsA(predicate((e) => '$e'.contains('404'))),
      );
    });
  });

  group('sha1 + zip reader', () {
    test('sha1 vectors + git blob', () {
      expect(sha1Hex(utf8.encode('abc')),
          'a9993e364706816aba3e25717850c26c9cd0d89d');
      // git hash-object of "hello\n"
      expect(gitBlobSha('hello\n'),
          'ce013625030ba8dba906f756967f9e9ca394464a');
    });

    test('stored zip round-trip via buildZip', () {
      final zip = buildZip({'owner-repo-abc/main.py': 'print(1)'});
      final (files, skipped) = GithubService.unzipRepoFiles(zip);
      expect(files, {'main.py': 'print(1)'});
      expect(skipped, isEmpty);
    });

    test('deflate entry extracts', () {
      final content = utf8.encode('hello deflate world ' * 20);
      final compressed =
          ZLibEncoder(raw: true).convert(content);
      final name = utf8.encode('o-r-sha/a.txt');
      final local = BytesBuilder()
        ..add((ByteData(30)
              ..setUint32(0, 0x04034b50, Endian.little)
              ..setUint16(8, 8, Endian.little)
              ..setUint32(18, compressed.length, Endian.little)
              ..setUint32(22, content.length, Endian.little)
              ..setUint16(26, name.length, Endian.little))
            .buffer
            .asUint8List())
        ..add(name)
        ..add(compressed);
      final localBytes = local.toBytes();
      final central = BytesBuilder()
        ..add((ByteData(46)
              ..setUint32(0, 0x02014b50, Endian.little)
              ..setUint16(10, 8, Endian.little)
              ..setUint32(20, compressed.length, Endian.little)
              ..setUint32(24, content.length, Endian.little)
              ..setUint16(28, name.length, Endian.little)
              ..setUint32(42, 0, Endian.little))
            .buffer
            .asUint8List())
        ..add(name);
      final centralBytes = central.toBytes();
      final eocd = (ByteData(22)
            ..setUint32(0, 0x06054b50, Endian.little)
            ..setUint16(10, 1, Endian.little)
            ..setUint32(12, centralBytes.length, Endian.little)
            ..setUint32(16, localBytes.length, Endian.little))
          .buffer
          .asUint8List();
      final zip = Uint8List.fromList(
          [...localBytes, ...centralBytes, ...eocd]);
      final entries = listZipEntries(zip);
      expect(extractZipEntry(zip, entries.single), content);
      final (files, _) = GithubService.unzipRepoFiles(zip);
      expect(files['a.txt'], utf8.decode(content));
    });

    test('binary entries skipped honestly', () {
      final zip = buildZipBytes({
        'o-r-sha/img.png': [0x89, 0x50, 0x00, 0x01],
        'o-r-sha/readme.md': utf8.encode('# hi'),
      });
      final (files, skipped) = GithubService.unzipRepoFiles(zip);
      expect(files.keys, ['readme.md']);
      expect(skipped.single, contains('binary'));
    });
  });

  group('github service (mock API)', () {
    test('verify + repos + status + push flow', () async {
      final calls = <String>[];
      Future<HttpResult> mock(String method, Uri url,
          {Map<String, String> headers = const {}, String? body}) async {
        calls.add('$method ${url.path}');
        expect(headers['Authorization'], 'Bearer test-token');
        Object payload;
        if (url.path == '/user') {
          payload = {'login': 'hidecard'};
        } else if (url.path == '/user/repos') {
          payload = [
            {
              'name': 'mm-code',
              'default_branch': 'main',
              'private': false,
              'description': 'app',
              'owner': {'login': 'hidecard'},
            }
          ];
        } else if (url.path.endsWith('/git/trees/main')) {
          payload = {
            'tree': [
              {'path': 'main.py', 'type': 'blob', 'sha': gitBlobSha('old')},
              {'path': 'gone.txt', 'type': 'blob', 'sha': 'abc'},
            ]
          };
        } else if (url.path.endsWith('/git/ref/heads/main')) {
          payload = {
            'object': {'sha': 'parent123'}
          };
        } else if (url.path.endsWith('/git/commits/parent123')) {
          payload = {
            'tree': {'sha': 'tree123'}
          };
        } else if (url.path.endsWith('/git/blobs')) {
          payload = {'sha': 'blobsha'};
        } else if (url.path.endsWith('/git/trees')) {
          payload = {'sha': 'newtree'};
        } else if (url.path.endsWith('/git/commits')) {
          final decoded = jsonDecode(body!) as Map;
          expect(decoded['message'], 'my commit');
          expect(decoded['parents'], ['parent123']);
          payload = {'sha': 'newcommit456'};
        } else if (url.path.endsWith('/git/refs/heads/main')) {
          final decoded = jsonDecode(body!) as Map;
          expect(decoded['force'], isFalse);
          payload = {};
        } else {
          return HttpResult(404, utf8.encode('{"message":"Not Found"}'));
        }
        return HttpResult(200, utf8.encode(jsonEncode(payload)));
      }

      final service = GithubService(token: 'test-token', fetcher: mock);
      expect(await service.verifyUser(), 'hidecard');
      final repos = await service.listRepos();
      expect(repos.single.fullName, 'hidecard/mm-code');

      const link =
          GithubLink(owner: 'hidecard', repo: 'mm-code', branch: 'main');
      final status = await service.status(link, {
        'main.py': 'new content',
        'added.js': 'x',
        'images/a.png': 'data:image/png;base64,xx',
      });
      expect(status.modified, ['main.py']);
      expect(status.added, ['added.js']);
      expect(status.deletedOnRemoteOnly, ['gone.txt']);
      expect(status.skippedBinary, ['images/a.png']);

      final sha = await service.push(
        link,
        {'main.py': 'new content', 'images/a.png': 'data:x'},
        message: 'my commit',
      );
      expect(sha, 'newcommit456');
      expect(calls, contains('PATCH /repos/hidecard/mm-code/git/refs/heads/main'));
    });

    test('401 explains token problem, token never in error', () async {
      Future<HttpResult> mock(String method, Uri url,
              {Map<String, String> headers = const {}, String? body}) async =>
          HttpResult(401, utf8.encode('{"message":"Bad credentials"}'));
      final service = GithubService(token: 'secret-token', fetcher: mock);
      try {
        await service.verifyUser();
        fail('should throw');
      } catch (e) {
        expect('$e', contains('401'));
        expect('$e', isNot(contains('secret-token')));
      }
    });

    test('link parse', () {
      expect(GithubLink.parse('hidecard/mm-code')!.fullName,
          'hidecard/mm-code');
      expect(GithubLink.parse('hidecard/mm-code.git')!.repo, 'mm-code');
      expect(GithubLink.parse('justone'), isNull);
      expect(GithubLink.parse('a/b/c'), isNull);
    });
  });
}
