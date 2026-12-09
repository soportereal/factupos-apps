/// #4287 (dueño, 8-dic): «cuando la aplicación se abra, que se asegure que tenga ícono en el escritorio;
/// si no está, que se cree solo». En Linux el .deb solo deja el acceso del MENÚ; el del escritorio lo pone esto.
/// Mejor esfuerzo: nunca frena el arranque ni avisa si falla.
library;

import 'dart:io';

/// Acceso del menú que instala el .deb (installer/linux/build-deb.sh).
const desktopMenuLinux = '/usr/share/applications/factupos-factusuper.desktop';
const nombreAccesoLinux = 'factupos-factusuper.desktop';

/// Carpeta del Escritorio del usuario en Linux: la de `user-dirs.dirs` (XDG_DESKTOP_DIR),
/// si no ~/Escritorio o ~/Desktop (la que exista). null = no hay escritorio.
String? carpetaEscritorioLinux(String home, {String? userDirs}) {
  final cfg = userDirs ?? _leer('$home/.config/user-dirs.dirs');
  if (cfg != null) {
    final m = RegExp(
      r'^XDG_DESKTOP_DIR="([^"]*)"',
      multiLine: true,
    ).firstMatch(cfg);
    if (m != null) {
      final d = m.group(1)!.replaceFirst(r'$HOME', home);
      // XDG_DESKTOP_DIR="$HOME/" = sin escritorio propio (el home hace de escritorio): no se toca.
      if (d.isNotEmpty && d.replaceAll(RegExp(r'/+$'), '') != home) return d;
    }
  }
  for (final d in ['$home/Escritorio', '$home/Desktop']) {
    if (Directory(d).existsSync()) return d;
  }
  return null;
}

String? _leer(String p) {
  try {
    final f = File(p);
    return f.existsSync() ? f.readAsStringSync() : null;
  } catch (_) {
    return null;
  }
}

/// Se llama al abrir la app. → true si CREÓ el ícono.
Future<bool> asegurarIconoEscritorio() async {
  try {
    if (Platform.isLinux) return await _linux();
    if (Platform.isWindows) return await _windows();
  } catch (_) {}
  return false;
}

Future<bool> _linux() async {
  // Solo la app instalada por el .deb (no al correrla desde el código o un tar).
  final origen = File(desktopMenuLinux);
  if (!origen.existsSync()) return false;
  final home = Platform.environment['HOME'] ?? '';
  if (home.isEmpty) return false;
  final dir = carpetaEscritorioLinux(home);
  if (dir == null) return false;
  final destino = File('$dir/$nombreAccesoLinux');
  if (destino.existsSync()) return false;
  await Directory(dir).create(recursive: true);
  await origen.copy(destino.path);
  await Process.run('chmod', ['+x', destino.path]);
  // GNOME/Cinnamon/Nemo: sin esto sale «lanzador no confiable». Si falla, igual queda el ícono.
  await Process.run('gio', [
    'set',
    destino.path,
    'metadata::trusted',
    'true',
  ]).catchError((_) => ProcessResult(0, 1, '', ''));
  return true;
}

Future<bool> _windows() async {
  final exe = Platform.resolvedExecutable;
  // Solo la app instalada (Inno Setup la pone en …\Programs\FactuSuper).
  if (!exe.toLowerCase().contains(r'\programs\factusuper\')) return false;
  final r = await Process.run('powershell', [
    '-NoProfile',
    '-NonInteractive',
    '-Command',
    r"$d=[Environment]::GetFolderPath('Desktop'); $l=Join-Path $d 'FactuSuper.lnk'; "
        r"if(Test-Path $l){'HAY'}else{$s=(New-Object -ComObject WScript.Shell).CreateShortcut($l); "
        "\$s.TargetPath='${exe.replaceAll("'", "''")}'; "
        "\$s.WorkingDirectory='${File(exe).parent.path.replaceAll("'", "''")}'; "
        r"$s.Save(); 'CREADO'}",
  ]);
  return '${r.stdout}'.contains('CREADO');
}
