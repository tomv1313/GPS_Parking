import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:maplibre/maplibre.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/offline_data_loader.dart';

/// Extracts `assets/data/caba_estacionamiento.pmtiles` once into the app's
/// local support directory and serves byte-range slices natively to MapLibre
/// via [MapLibreNetwork.resourceProvider] (`pmtiles://baquia://...`), 100%
/// offline without opening cleartext HTTP sockets or pinning the 4.6 MB archive
/// in Dart heap memory.
class LocalPmtilesProvider {
  LocalPmtilesProvider({
    AssetBundle? bundle,
    Future<Directory> Function()? supportDirProvider,
    this.registerWithMapLibre = true,
  })  : _bundle = bundle ?? rootBundle,
        _supportDirProvider =
            supportDirProvider ?? getApplicationSupportDirectory;

  static const String schemePrefix = 'baquia://';
  static const String archiveVirtualUrl =
      '${schemePrefix}caba_estacionamiento.pmtiles';
  static const String vectorSourceUrl = 'pmtiles://$archiveVirtualUrl';
  static const String _localFileName = 'caba_estacionamiento.pmtiles';

  final AssetBundle _bundle;
  final Future<Directory> Function() _supportDirProvider;
  final bool registerWithMapLibre;

  RandomAccessFile? _raf;
  File? _extractedFile;
  int _fileLength = 0;
  Future<String>? _initFuture;

  File? get extractedFile => _extractedFile;
  int get fileLength => _fileLength;
  bool get isReady => _raf != null && _fileLength > 0;

  /// Ensures the PMTiles archive is extracted on disk, opens it for ranged
  /// reads, registers the `baquia://` [ResourceProvider] with MapLibre, and
  /// returns [vectorSourceUrl]. Safe to call multiple times concurrently.
  Future<String> ensureReady() {
    return _initFuture ??= _initialize();
  }

  Future<String> _initialize() async {
    final supportDir = await _supportDirProvider();
    if (!supportDir.existsSync()) {
      await supportDir.create(recursive: true);
    }

    final targetFile = File(p.join(supportDir.path, _localFileName));
    await _extractIfNeeded(targetFile);

    await _raf?.close();
    _extractedFile = targetFile;
    _fileLength = await targetFile.length();
    _raf = await targetFile.open(mode: FileMode.read);

    if (registerWithMapLibre) {
      MapLibreNetwork.resourceProvider = ResourceProvider(
        routes: const [ResourceRoute(urlPrefix: schemePrefix)],
        callback: handleResourceRequest,
      );
    }

    return vectorSourceUrl;
  }

  Future<void> _extractIfNeeded(File targetFile) async {
    final byteData = await _bundle.load(cabaPmtilesAssetPath);
    final expectedLen = byteData.lengthInBytes;

    if (targetFile.existsSync()) {
      final currentLen = await targetFile.length();
      if (currentLen == expectedLen) {
        return;
      }
    }

    final tmpFile = File('${targetFile.path}.tmp');
    final bytes = Uint8List.sublistView(byteData);
    await tmpFile.writeAsBytes(bytes, flush: true);
    if (targetFile.existsSync()) {
      await targetFile.delete();
    }
    await tmpFile.rename(targetFile.path);
  }

  /// Handles a [ResourceRequest] matched by the `baquia://` route.
  /// Exposed publicly so unit tests can verify exact byte-range slicing.
  ResourceResponse handleResourceRequest(ResourceRequest request) {
    if (request.url != archiveVirtualUrl) {
      return const ResourceResponse.notFound();
    }
    final raf = _raf;
    if (raf == null || _fileLength <= 0) {
      return const ResourceResponse.error('PMTiles archive is not initialized');
    }

    final range = request.range;
    if (range == null) {
      raf.setPositionSync(0);
      return ResourceResponse.bytes(raf.readSync(_fileLength));
    }

    final start = math.max(0, range.start);
    if (start >= _fileLength) {
      return const ResourceResponse.noContent();
    }
    final endExclusive = math.min(range.end + 1, _fileLength);
    final count = endExclusive - start;
    if (count <= 0) {
      return const ResourceResponse.noContent();
    }

    raf.setPositionSync(start);
    final slice = raf.readSync(count);
    return ResourceResponse.bytes(slice);
  }

  Future<void> dispose() async {
    if (registerWithMapLibre &&
        MapLibreNetwork.resourceProvider?.callback == handleResourceRequest) {
      MapLibreNetwork.resourceProvider = null;
    }
    final raf = _raf;
    _raf = null;
    _initFuture = null;
    await raf?.close();
  }
}
