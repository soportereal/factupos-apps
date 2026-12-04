/// Actualización de la app (#3957). Dueño (25-nov-2026): «se va a actualizar sola, solo que le pongan aviso al usuario
/// que si desea actualizar ahora» · «esa aplicación va a trabajar en un supermercado, entonces el usuario tiene que decir
/// cuándo actualiza». O sea: la app REVISA sola si hay versión nueva y AVISA; nunca se actualiza sin que el cajero diga
/// «Actualizar ahora». El aviso sale en la ENTRADA (entre cajeros), nunca a media venta.
///
/// La versión publicada sale del mismo `FactuSuper_version.json` que usa la lista de «Aplicaciones FactuPOS».
/// Windows: baja el instalador y lo corre en silencio (/SILENT); el instalador la vuelve a abrir al terminar.
/// Linux (FactuPOS OS): el paquete `factupos-factusuper` del repo apt. «Actualizar ahora» usa el MISMO servicio con que
/// instala la Tienda (factupos-apps-op@instalar-<paquete>, sin clave por su regla polkit; op.sh solo acepta paquetes del
/// repo FactuPOS), revisa que quedó la versión nueva y la vuelve a abrir. Solo si la app es la instalada por el .deb.
/// Android: baja el APK a la caché de la app y abre el INSTALADOR de Android (canal factusuper/actualizar en
/// MainActivity.kt); el cajero confirma ahí. Requiere el APK firmado SIEMPRE con la misma llave (la de la casa, CI).
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../app/sabor.dart';

const String _jsonVersion =
    'https://soportereal.com/software/factupos-app/windows/FactuSuper_version.json';

/// Android NO mira el json de Windows (#4154): en el #4061 salió la 1.10.3 solo para Windows/Linux, el APK siguió en la
/// 1.10.2 y el teléfono bajaba e instalaba la MISMA versión una y otra vez («nunca se aplica»). Android pregunta al
/// catálogo de FactuPOS Apps, que lee la versión DEL APK publicado, y compara por versionCode.
const String _catalogoAndroid =
    'https://soportereal.com/descarga/catalogo_android.php';

class VersionNueva {
  final String actual, nueva, url;
  const VersionNueva(this.actual, this.nueva, this.url);
}

/// -1 / 0 / 1 comparando «1.0.10» con «1.0.9» como números.
int compararVersion(String a, String b) {
  List<int> p(String v) =>
      v.split(RegExp(r'[.+-]')).map((x) => int.tryParse(x) ?? 0).toList();
  final x = p(a), y = p(b);
  for (var i = 0; i < 3; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d.sign;
  }
  return 0;
}

/// null si no hay nada nuevo, no hay internet o la plataforma no se actualiza sola todavía.
Future<VersionNueva?> buscarVersionNueva({http.Client? cliente}) async {
  if (!Platform.isWindows && !Platform.isAndroid && !linuxSeActualiza()) {
    return null;
  }
  final c = cliente ?? http.Client();
  try {
    final actual = (await PackageInfo.fromPlatform()).version;
    final r = await c
        .get(
          Uri.parse(Platform.isAndroid ? _catalogoAndroid : _jsonVersion),
          headers: {
            'User-Agent':
                '${sabor.esMovil ? 'FactuMovil' : 'FactuSuper'}-App/$actual',
          },
        )
        .timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) return null;
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    if (Platform.isAndroid) {
      final info = await PackageInfo.fromPlatform();
      return versionNuevaAndroid(
        j,
        info.packageName,
        int.tryParse(info.buildNumber) ?? 0,
        actual,
      );
    }
    final nueva = '${j['version'] ?? ''}';
    final url = Platform.isAndroid ? apkAndroid : '${j['downloadUrl'] ?? ''}';
    if (nueva.isEmpty || !url.startsWith('https://soportereal.com/'))
      return null;
    return compararVersion(nueva, actual) > 0
        ? VersionNueva(actual, nueva, url)
        : null;
  } catch (_) {
    return null;
  } finally {
    if (cliente == null) c.close();
  }
}

/// Android (#4154): busca SU paquete en el catálogo y hay versión nueva solo si el APK publicado trae un versionCode
/// MAYOR que el instalado. Así nunca ofrece bajar el mismo APK que ya tiene.
VersionNueva? versionNuevaAndroid(
  dynamic catalogo,
  String paquete,
  int codigoActual,
  String actual,
) {
  final apps = catalogo is Map ? catalogo['apps'] : null;
  if (apps is! List) return null;
  for (final a in apps) {
    if (a is! Map || '${a['paquete'] ?? ''}' != paquete) continue;
    final codigo = int.tryParse('${a['versionCode'] ?? ''}') ?? 0;
    final nueva = '${a['version'] ?? ''}';
    final url = '${a['url'] ?? ''}';
    if (codigo <= codigoActual || nueva.isEmpty) return null;
    if (!url.startsWith('https://soportereal.com/')) return null;
    return VersionNueva(actual, nueva, url);
  }
  return null;
}

/// Las dos apps salen del mismo código con la MISMA versión (FactuSuper_version.json); cada una baja su APK.
String get apkAndroid =>
    'https://soportereal.com/software/factupos-app/android/${sabor.apk}';
const _canalAndroid = MethodChannel('factusuper/actualizar');

const paqueteLinux = 'factupos-factusuper';
const _opTienda = '/usr/lib/factupos-apps/op.sh';

/// En Linux solo se actualiza la app instalada por el paquete (en /opt/factusuper) y con la Tienda en el equipo.
bool linuxSeActualiza() =>
    Platform.isLinux &&
    Platform.resolvedExecutable.startsWith('/opt/factusuper/') &&
    File(_opTienda).existsSync();

/// La versión del paquete instalado (dpkg), o '' si no se puede saber.
Future<String> versionPaqueteLinux() async {
  try {
    final r = await Process.run('dpkg-query', [
      '-W',
      '-f',
      r'${Version}',
      paqueteLinux,
    ]);
    return r.exitCode == 0 ? '${r.stdout}'.trim() : '';
  } catch (_) {
    return '';
  }
}

/// Linux: instala la versión nueva por el servicio de la Tienda, revisa con dpkg y vuelve a abrir la app.
Future<void> _instalarLinux(VersionNueva v) async {
  final r = await Process.run('systemctl', [
    'start',
    'factupos-apps-op@instalar-$paqueteLinux.service',
  ]);
  if (r.exitCode != 0) {
    throw Exception(
      'No se pudo actualizar: ${'${r.stderr}'.trim().isEmpty ? 'el servicio de la Tienda no terminó bien' : '${r.stderr}'.trim()}',
    );
  }
  final quedo = await versionPaqueteLinux();
  if (compararVersion(quedo, v.nueva) < 0) {
    throw Exception(
      'La versión ${v.nueva} todavía no está en el repositorio de FactuPOS OS (quedó la $quedo). Pruebe más tarde.',
    );
  }
  await Process.start(
    '/usr/bin/factusuper',
    const [],
    mode: ProcessStartMode.detached,
  );
  exit(0);
}

/// Baja el instalador y lo arranca en silencio; la app se cierra para que se pueda reemplazar.
/// El instalador (factusuper.iss, [Run] con WizardSilent) la vuelve a abrir solo.
Future<void> instalarVersion(
  VersionNueva v, {
  void Function(int bajado, int total)? avance,
}) async {
  if (Platform.isLinux) return _instalarLinux(v);
  final c = http.Client();
  try {
    final req = http.Request('GET', Uri.parse(v.url))
      ..headers['User-Agent'] = 'FactuSuper-App/${v.actual}';
    final r = await c.send(req);
    if (r.statusCode != 200)
      throw Exception(
        'No se pudo bajar la versión nueva (HTTP ${r.statusCode})',
      );
    final total = r.contentLength ?? 0;
    final File f;
    if (Platform.isAndroid) {
      // La caché de la app (cacheDir): es la carpeta que MainActivity acepta y que su FileProvider comparte.
      final dir = Directory(
        '${(await getTemporaryDirectory()).path}/actualizacion',
      );
      if (await dir.exists()) await dir.delete(recursive: true);
      await dir.create(recursive: true);
      f = File('${dir.path}/FactuSuper-${v.nueva}.apk');
    } else {
      f = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}FactuSuper-Setup-${v.nueva}.exe',
      );
    }
    final s = f.openWrite();
    var bajado = 0;
    await for (final trozo in r.stream) {
      s.add(trozo);
      bajado += trozo.length;
      avance?.call(bajado, total);
    }
    await s.close();
    if (total > 0 && await f.length() != total)
      throw Exception('La descarga quedó incompleta: intente de nuevo');
    if (Platform.isAndroid) {
      final r = await _canalAndroid.invokeMethod<String>('instalar', {
        'ruta': f.path,
      });
      if (r == 'permiso') {
        throw Exception(
          'Permita «Instalar apps desconocidas» para FactuSuper en el ajuste que se abrió y vuelva a tocar «Actualizar ahora».',
        );
      }
      return; // el instalador de Android sigue solo; al terminar, Android cierra y reabre la app
    }
    await Process.start(f.path, [
      '/SILENT',
      '/SUPPRESSMSGBOXES',
      '/NORESTART',
      '/CLOSEAPPLICATIONS',
    ], mode: ProcessStartMode.detached);
    exit(0);
  } finally {
    c.close();
  }
}
