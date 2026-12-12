// #3957 F2 — ADELANTO de una venta a crédito (paso 8 de la web): viaja en la venta guardada, se aplica apenas el servidor
// devuelve la factura (con la fecha y el cliente que da el servidor), sin red se reintenta, nunca dos veces, y si el
// servidor lo rechaza queda el aviso para CxC sin frenar la cola.
import 'dart:convert';
import 'dart:io';

import 'package:factusuper/caja/cola.dart';
import 'package:factusuper/datos/almacen.dart';
import 'package:factusuper/datos/conexion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late Directory tmp;
  final pedidos = <(String, Map<String, dynamic>)>[];
  var sinRedAdelanto = false;
  var respuestaAplicar = <String, dynamic>{
    'success': true,
    'recibo': '0000001820',
  };
  var reciboPrevio = '';

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('fs_ade');
    pedidos.clear();
    sinRedAdelanto = false;
    reciboPrevio = '';
    respuestaAplicar = {'success': true, 'recibo': '0000001820'};
    conexionClientePrueba = () => MockClient((r) async {
      final ruta = '${r.url.path.split('/').last}?${r.url.query}';
      final b = jsonDecode(r.body) as Map<String, dynamic>;
      pedidos.add((ruta, b));
      Map<String, dynamic> j;
      if (ruta.startsWith('venta_procesar.php')) {
        j = {
          'estado': 'procesada',
          'factura': {'numero': '00200005010000000016'},
        };
      } else {
        if (sinRedAdelanto) throw const SocketException('sin red');
        j = switch (r.url.query) {
          'paso=preparar' => {
            'success': true,
            'fecha': '2026-12-03',
            'cliente': '242',
            'total': 500,
            'credito': true,
            'recibo': reciboPrevio,
          },
          'paso=aplicar' => respuestaAplicar,
          _ => {'success': true},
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
    await tmp.delete(recursive: true);
  });

  Map<String, dynamic> venta(String id, {bool imprimir = true}) => {
    'transaccionId': id,
    // De HOY: la cola borra lo terminado con más de 7 días (con una fecha fija, la prueba vencía sola).
    'cobradoEn': DateTime.now().toUtc().toIso8601String(),
    'total': 500,
    'usuario': '00006',
    'imprimir': imprimir,
    'tipoPago': 'credito',
    'cliente': {'codigo': '242'},
    'documento': {'idProceso': '02-001-00006-100000-03'},
    'lineas': [],
  };
  const ad = {
    'monto': 200.0,
    'cuenta': '110101',
    'comprobante': 'SINPE 555',
    'detalle': 'Abono de una vez',
  };
  Iterable<String> rutas() => pedidos.map((p) => p.$1);

  test(
    'se aplica con la fecha y el cliente del servidor, e imprime el recibo',
    () async {
      final cola = Cola(Almacen(tmp), 'demoferre', 'fs1.${'a' * 64}');
      await cola.agregar(venta('t1'), adelanto: Map.of(ad));
      // el adelanto NO viaja en el paquete de la venta
      expect(
        (cola.ventas.first['paquete'] as Map).containsKey('adelanto'),
        isFalse,
      );
      final r = await cola.enviar();
      expect(r.procesadas, 1);
      expect(rutas(), [
        'venta_procesar.php?',
        'adelanto_paso.php?paso=preparar',
        'adelanto_paso.php?paso=aplicar',
        'adelanto_paso.php?paso=imprimir',
      ]);
      final b = pedidos[2].$2;
      expect(b['fecha'], '2026-12-03');
      expect(b['cliente'], '242');
      expect(b['cuenta_contable'], '110101');
      expect(b['referencia'], 'SINPE 555');
      expect(b['detalle'], 'Abono de una vez');
      expect(b['documentos'], [
        {'numero': '00200005010000000016', 'monto': 200.0},
      ]);
      expect(pedidos[3].$2, {'recibo': '0000001820'});
      expect((cola.ventas.first['adelanto'] as Map)['recibo'], '0000001820');
      expect(r.adelantos.single.$2, isFalse);
      expect(cola.adelantosPendientes, isEmpty);
      // otro envío no lo vuelve a aplicar
      pedidos.clear();
      await cola.enviar();
      expect(rutas(), isEmpty);
    },
  );

  test('sin red: queda pendiente y sale en el próximo envío', () async {
    final cola = Cola(Almacen(tmp), 'demoferre', 'fs1.${'a' * 64}');
    await cola.agregar(venta('t2', imprimir: false), adelanto: Map.of(ad));
    sinRedAdelanto = true;
    await cola.enviar();
    expect(cola.ventas.first['estado'], 'procesada');
    expect(cola.adelantosPendientes, hasLength(1));
    // sigue pendiente aunque se vuelva a abrir la caja
    final otra = Cola(Almacen(tmp), 'demoferre', 'fs1.${'a' * 64}');
    await otra.cargar();
    expect(otra.adelantosPendientes, hasLength(1));
    sinRedAdelanto = false;
    pedidos.clear();
    await otra.enviar();
    expect(rutas(), [
      'adelanto_paso.php?paso=preparar',
      'adelanto_paso.php?paso=aplicar',
    ]); // «No imprime»: sin papel del recibo
    expect(otra.adelantosPendientes, isEmpty);
  });

  test(
    'si la factura ya tiene recibo (se cortó la respuesta) no se hace otro',
    () async {
      reciboPrevio = '0000001819';
      final cola = Cola(Almacen(tmp), 'demoferre', 'fs1.${'a' * 64}');
      await cola.agregar(venta('t3'), adelanto: Map.of(ad));
      await cola.enviar();
      expect(rutas(), [
        'venta_procesar.php?',
        'adelanto_paso.php?paso=preparar',
      ]);
      expect((cola.ventas.first['adelanto'] as Map)['recibo'], '0000001819');
    },
  );

  test('rechazado por el servidor: aviso para CxC y no se insiste', () async {
    respuestaAplicar = {
      'success': false,
      'error': 'No tiene permiso para realizar abonos a cuentas CxC (253)',
    };
    final cola = Cola(Almacen(tmp), 'demoferre', 'fs1.${'a' * 64}');
    await cola.agregar(venta('t4'), adelanto: Map.of(ad));
    final r = await cola.enviar();
    expect(r.adelantos.single.$2, isTrue);
    expect(r.adelantos.single.$1, contains('(253)'));
    expect(r.adelantos.single.$1, contains('Cuentas por Cobrar'));
    expect(
      cola.ventas.first['avisos'].toString(),
      contains('Adelanto NO aplicado'),
    );
    expect(cola.adelantosPendientes, isEmpty);
    pedidos.clear();
    await cola.enviar();
    expect(rutas(), isEmpty);
  });
}
