// #4287: carpeta del escritorio en Linux para el acceso directo que la app repone al abrir.
import 'dart:io';

import 'package:factusuper/datos/icono_escritorio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Linux: user-dirs manda; \$HOME solo = sin escritorio; si no, Escritorio o Desktop', () {
    final h = Directory.systemTemp.createTempSync('fs4287').path;
    expect(
      carpetaEscritorioLinux(h, userDirs: 'XDG_DESKTOP_DIR="\$HOME/Mesa"\n'),
      '$h/Mesa',
    );
    expect(
      carpetaEscritorioLinux(h, userDirs: 'XDG_DESKTOP_DIR="\$HOME/"\n'),
      isNull,
    );
    expect(carpetaEscritorioLinux(h, userDirs: ''), isNull);
    Directory('$h/Desktop').createSync();
    expect(carpetaEscritorioLinux(h, userDirs: ''), '$h/Desktop');
    Directory('$h/Escritorio').createSync();
    expect(carpetaEscritorioLinux(h, userDirs: ''), '$h/Escritorio');
    Directory(h).deleteSync(recursive: true);
  });
}
