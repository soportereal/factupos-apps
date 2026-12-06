// #3957 — MSE-009 «Solicitar autorización» (réplica de la web #4079): desde la clave de supervisor (MV-109) se le pide
// por WhatsApp a quien tiene el permiso; al aprobar, la app usa la autorización y sigue con ESE supervisor.
import 'dart:convert';

import 'package:factusuper/caja/cajeros.dart';
import 'package:factusuper/caja/documento.dart';
import 'package:factusuper/datos/conexion.dart';
import 'package:factusuper/ui/dialogos.dart';
import 'package:factusuper/ui/solicitar_autorizacion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _j(Object o) => http.Response.bytes(
  utf8.encode(jsonEncode(o)),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

final _cajeros = Cajeros({
  'usuarios': [
    {'usuario': '00006', 'nombre': 'Ana'},
    {'usuario': '09029', 'nombre': 'Admin'},
  ],
});

Future<void> _abrir(
  WidgetTester t,
  void Function(Object?) fin, {
  String permiso = '314',
}) async {
  await t.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () async => fin(
            await dialogoSupervisor(
              c,
              _cajeros,
              Validacion(permiso: permiso, motivo: 'Sin crédito disponible'),
              detalle: 'Sin crédito — cliente Juan — crédito por CRC 1,000.00',
            ),
          ),
          child: const Text('abrir'),
        ),
      ),
    ),
  );
  await t.tap(find.text('abrir'));
  await t.pumpAndSettle();
}

Future<void> _red(WidgetTester t, [int veces = 3]) async {
  for (var i = 0; i < veces; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  tearDown(() {
    conexionClientePrueba = null;
    solicitudRemota = null;
  });

  testWidgets(
    'sin solicitud remota (o permiso que no se solicita) no hay botón',
    (t) async {
      await _abrir(t, (_) {});
      expect(find.byKey(const Key('mv109-solicitar')), findsNothing);
      solicitudRemota = const SolicitudRemota(
        llave: 'k',
        cajero: '00006',
        documento: 'Venta nueva FactuMóvil',
      );
      await t.tap(find.text('Cancelar'));
      await t.pumpAndSettle();
      await _abrir(t, (_) {}, permiso: '141');
      expect(find.byKey(const Key('mv109-solicitar')), findsNothing);
    },
  );

  testWidgets('pedir → aprobada → usar: vuelve el supervisor que aprobó', (
    t,
  ) async {
    sondeoAutorizacion = const Duration(milliseconds: 50);
    solicitudRemota = const SolicitudRemota(
      llave: 'k',
      cajero: '00006',
      documento: 'Venta nueva FactuMóvil',
    );
    final pedidos = <String, Map>{};
    var consultas = 0;
    conexionClientePrueba = () => MockClient((r) async {
      final paso = r.url.queryParameters['paso'] ?? '';
      pedidos[paso] = jsonDecode(r.body) as Map;
      expect(r.headers['X-FS-Cajero'], '00006');
      switch (paso) {
        case 'usuarios':
          return _j({
            'success': true,
            'usuarios': [
              {'codigo': '09029', 'nombre': 'Admin'},
            ],
          });
        case 'solicitar':
          return _j({
            'success': true,
            'id': 15,
            'nombre': 'Admin',
            'minutos': 5,
          });
        case 'estado':
          consultas++;
          return _j({
            'success': true,
            'estado': consultas < 6 ? 'pendiente' : 'aprobada',
            'nombre': 'Admin',
          });
        case 'usar':
          return _j({'success': true, 'nombre': 'Admin', 'codigo': '09029'});
      }
      return _j({'success': false});
    });
    Object? res;
    await _abrir(t, (r) => res = r);
    await t.tap(find.byKey(const Key('mv109-solicitar')));
    await t.pump();
    await _red(t);
    expect(
      find.textContaining('Solo aparecen los 1 usuario(s)'),
      findsOneWidget,
    );
    expect(pedidos['usuarios'], {'permiso': '314'});
    await t.tap(find.byKey(const Key('mse009-usuario')));
    await t.pumpAndSettle();
    await t.tap(find.text('Admin (09029)').last);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('mse009-enviar')));
    await _red(t, 1);
    expect(
      find.textContaining('Se le envió la solicitud a Admin'),
      findsOneWidget,
    );
    expect(pedidos['solicitar']!['autoriza'], '09029');
    expect(pedidos['solicitar']!['documento'], 'Venta nueva FactuMóvil');
    expect(
      pedidos['solicitar']!['detalle'],
      contains('crédito por CRC 1,000.00'),
    );
    await _red(t, 12);
    expect(pedidos['usar'], {
      'id': 15,
      'permiso': '314',
      'documento': 'Venta nueva FactuMóvil',
    });
    await t.pumpAndSettle();
    expect(res, isA<Cajero>());
    final aprobo = res as Cajero;
    expect(aprobo.usuario, '09029');
    expect(aprobo.nombre, 'Admin');
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('rechazada: lo dice y no autoriza', (t) async {
    sondeoAutorizacion = const Duration(milliseconds: 50);
    solicitudRemota = const SolicitudRemota(
      llave: 'k',
      cajero: '00006',
      documento: 'Venta nueva FactuSuper',
    );
    conexionClientePrueba = () => MockClient((r) async {
      switch (r.url.queryParameters['paso']) {
        case 'usuarios':
          return _j({
            'success': true,
            'usuarios': [
              {'codigo': '09029', 'nombre': 'Admin'},
            ],
          });
        case 'solicitar':
          return _j({
            'success': true,
            'id': 16,
            'nombre': 'Admin',
            'minutos': 5,
          });
        case 'estado':
          return _j({
            'success': true,
            'estado': 'rechazada',
            'nombre': 'Admin',
          });
      }
      return _j({'success': false});
    });
    await _abrir(t, (_) {}, permiso: '023');
    await t.tap(find.byKey(const Key('mv109-solicitar')));
    await t.pump();
    await _red(t);
    await t.tap(find.byKey(const Key('mse009-usuario')));
    await t.pumpAndSettle();
    await t.tap(find.text('Admin (09029)').last);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('mse009-enviar')));
    await _red(t, 6);
    expect(find.text('Admin rechazó la solicitud.'), findsOneWidget);
  });

  testWidgets('sin internet: lo avisa y no deja enviar', (t) async {
    solicitudRemota = const SolicitudRemota(
      llave: 'k',
      cajero: '00006',
      documento: 'Venta nueva FactuMóvil',
    );
    conexionClientePrueba = () =>
        MockClient((r) async => throw Exception('sin red'));
    await _abrir(t, (_) {});
    await t.tap(find.byKey(const Key('mv109-solicitar')));
    await t.pump();
    await _red(t);
    expect(
      find.text('Solicitar la autorización necesita internet.'),
      findsOneWidget,
    );
    final b = t.widget<ButtonStyleButton>(
      find.byKey(const Key('mse009-enviar')),
    );
    expect(b.onPressed, isNull);
  });
}
