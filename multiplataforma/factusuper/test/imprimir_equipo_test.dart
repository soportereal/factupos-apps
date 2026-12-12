// #3957 — Estación con impresora Bluetooth/Bridge (ruta 2/3): el servidor no la alcanza ({enEquipo:true}); la app pide el
// tiquete (venta_texto.php = el texto de la web para Bluetooth) y lo manda a FactuPOS Print del equipo, una hoja por copia,
// en la cola con el número de impresora de la estación. Sin red queda pendiente; si la impresora falla, aviso y no insiste.
import 'dart:convert';
import 'dart:io';

import 'package:factusuper/caja/cajon.dart';
import 'package:factusuper/caja/cola.dart';
import 'package:factusuper/datos/almacen.dart';
import 'package:factusuper/datos/conexion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late Directory tmp;
  late HttpServer srv;
  final hojas = <Map<String, dynamic>>[];
  final pedidos = <(String, Map<String, dynamic>)>[];
  var printFalla = false;
  var sinRedTexto = false;
  var enEquipo = true;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('fs_imp');
    hojas.clear();
    pedidos.clear();
    printFalla = false;
    sinRedTexto = false;
    enEquipo = true;
    srv = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    puertoPrint = 'http://127.0.0.1:${srv.port}';
    srv.listen((r) async {
      if (r.uri.path == '/ping') {
        r.response.write(
          jsonEncode({
            'ok': true,
            'colas': [
              {'code': '340', 'empresa': 'demoferre'},
              {'queue': '0301', 'empresa': '', 'impresora': 'EPSON'},
              {'code': '999', 'empresa': 'otra'},
            ],
          }),
        );
      } else {
        final b = jsonDecode(await utf8.decoder.bind(r).join()) as Map;
        hojas.add(Map<String, dynamic>.from(b));
        r.response.write(
          jsonEncode(
            printFalla
                ? {'ok': false, 'mensaje': 'La impresora Bluetooth no responde'}
                : {'ok': true},
          ),
        );
      }
      await r.response.close();
    });
    conexionClientePrueba = () => MockClient((r) async {
      final ruta = r.url.path.split('/').last;
      final b = jsonDecode(r.body) as Map<String, dynamic>;
      pedidos.add((ruta, b));
      Map<String, dynamic> j;
      if (ruta == 'venta_procesar.php') {
        j = {
          'estado': 'procesada',
          'factura': {'numero': '00200005010000000016'},
          'impresion': enEquipo
              ? {'ok': false, 'enEquipo': true, 'ruta': 2}
              : {'ok': true, 'ruta': 4},
        };
      } else {
        if (sinRedTexto) throw const SocketException('sin red');
        j = {
          'success': true,
          'texto': 'ORIGINAL\nCOPIA',
          'textos': ['HOJA ORIGINAL', 'HOJA COPIA'],
          'copias': 1,
        };
      }
      return http.Response(
        jsonEncode(j),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
  });
  tearDown(() async {
    conexionClientePrueba = null;
    puertoPrint = 'http://127.0.0.1:9302';
    await srv.close(force: true);
    await tmp.delete(recursive: true);
  });

  Map<String, dynamic> venta(String id) => {
    'transaccionId': id,
    // De HOY: la cola borra lo terminado con más de 7 días (con una fecha fija, la prueba vencía sola).
    'cobradoEn': DateTime.now().toUtc().toIso8601String(),
    'total': 500,
    'usuario': '00006',
    'tipoPago': 'contado',
    'cliente': {'codigo': 'SN'},
    'documento': {'idProceso': 'x-$id', 'tipoDocumento': '04'},
    'impresion': {
      'imprimir': true,
      'ruta': 2,
      'impresora': '340',
      'formato': 'FIPVIVI002',
      'ancho': 32,
      'copias': 0,
    },
    'lineas': [],
  };
  String texto(Map h) => latin1.decode(base64Decode('${h['data']}'));

  test(
    'ruta Bluetooth: el equipo imprime cada copia en la cola de la estación',
    () async {
      final cola = Cola(Almacen(tmp), 'demoferre', 'fs1.${'a' * 64}');
      await cola.agregar(venta('t1'));
      final r = await cola.enviar();
      expect(r.procesadas, 1);
      expect(pedidos.map((p) => p.$1), [
        'venta_procesar.php',
        'venta_texto.php',
      ]);
      expect(pedidos[1].$2, {
        'numero': '00200005010000000016',
        'tipo': '04',
        'formato': 'FIPVIVI002',
        'ancho': 32,
        'copias': 0,
      });
      expect(hojas.map((h) => h['queue']), ['340', '340']);
      expect(hojas.map(texto), ['HOJA ORIGINAL', 'HOJA COPIA']);
      expect(hojas.first['empresa'], 'demoferre');
      expect(r.impresiones.single, (
        'Impresa la factura 00200005010000000016',
        false,
      ));
      expect(cola.impresionesPendientes, isEmpty);
      pedidos.clear();
      await cola.enviar();
      expect(pedidos, isEmpty); // no se imprime dos veces
    },
  );

  test('ruta de cola (4): imprime el servidor, el equipo no', () async {
    enEquipo = false;
    final cola = Cola(Almacen(tmp), 'demoferre', 'fs1.${'a' * 64}');
    await cola.agregar(venta('t2'));
    final r = await cola.enviar();
    expect(pedidos.map((p) => p.$1), ['venta_procesar.php']);
    expect(hojas, isEmpty);
    expect(r.impresiones, isEmpty);
  });

  test('sin red al pedir el tiquete: queda pendiente y sale después', () async {
    final cola = Cola(Almacen(tmp), 'demoferre', 'fs1.${'a' * 64}');
    await cola.agregar(venta('t3'));
    sinRedTexto = true;
    await cola.enviar();
    expect(cola.impresionesPendientes, hasLength(1));
    final otra = Cola(Almacen(tmp), 'demoferre', 'fs1.${'a' * 64}');
    await otra.cargar();
    expect(otra.impresionesPendientes, hasLength(1));
    sinRedTexto = false;
    await otra.enviar();
    expect(hojas, hasLength(2));
    expect(otra.impresionesPendientes, isEmpty);
  });

  test('la impresora falla: aviso para reimprimir y no insiste', () async {
    printFalla = true;
    final cola = Cola(Almacen(tmp), 'demoferre', 'fs1.${'a' * 64}');
    await cola.agregar(venta('t4'));
    final r = await cola.enviar();
    expect(r.impresiones.single.$2, isTrue);
    expect(
      r.impresiones.single.$1,
      contains('La impresora Bluetooth no responde'),
    );
    expect(r.impresiones.single.$1, contains('Reimprímala'));
    expect(cola.ventas.first['avisos'].toString(), contains('Impresión:'));
    expect(cola.impresionesPendientes, isEmpty);
  });

  test(
    'ping: colas de ESTA empresa (o de todas), sin ceros a la izquierda',
    () async {
      final p = await pingPrint();
      expect(colasDePrint(p!, 'demoferre'), {'340': '', '301': 'EPSON'});
      await srv.close(force: true);
      expect(await pingPrint(), isNull);
    },
  );
}
