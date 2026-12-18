// #3957 — CAPTURAS de las pantallas con datos de ejemplo (para revisar el diseño sin un Windows a mano).
// Corre solo con FS_CAPTURAS=<carpeta>: flutter test test/capturas_test.dart (deja los PNG ahí).
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:factusuper/app/sabor.dart';
import 'package:factusuper/ui/vista_lineas.dart';
import 'package:factusuper/caja/cajon.dart' show pingPrintPrueba;
import 'package:factusuper/caja/cajeros.dart';
import 'package:factusuper/caja/cola.dart';
import 'package:factusuper/caja/datos_caja.dart';
import 'package:factusuper/caja/estacion_config.dart';
import 'package:factusuper/ui/dialogos_caja.dart';

import 'estacion_config_test.dart' show respuestaGet;

import 'package:factusuper/datos/almacen.dart';
import 'package:factusuper/datos/conexion.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:factusuper/pantallas/caja.dart';
import 'package:factusuper/pantallas/configuracion.dart';
import 'package:factusuper/pantallas/entrada.dart';
import 'package:factusuper/ui/tema.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final salida = Platform.environment['FS_CAPTURAS'] ?? '';

Future<void> fuentes() async {
  final inter = FontLoader('Inter');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    inter.addFont(
      File('assets/fonts/Inter-$w.ttf')
          .readAsBytes()
          .then((b) => ByteData.view(b.buffer)),
    );
  }
  await inter.load();
  final iconos = FontLoader('MaterialIcons');
  final sdk =
      Platform.environment['FLUTTER_ROOT'] ??
      '${Platform.environment['HOME']}/flutter';
  iconos.addFont(
    File('$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf')
        .readAsBytes()
        .then((b) => ByteData.view(b.buffer)),
  );
  await iconos.load();
}

final marco = GlobalKey();
Widget app(Widget home) => RepaintBoundary(
  key: marco,
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: temaFactuSuper(),
    home: home,
  ),
);

/// Misma pausa con o sin fotos: así la prueba corre igual en `flutter test` a secas.
Future<void> fotoSi(WidgetTester t, String nombre) async {
  if (salida.isNotEmpty) return foto(t, nombre);
  await t.pump(const Duration(milliseconds: 400));
}

/// Total de la venta en pantalla (el texto del botón de total de FactuMóvil).
double doc0Total(WidgetTester t) {
  final w = find.byKey(const Key('fm-total')).evaluate().single.widget as Text;
  return double.parse((w.data ?? '0').replaceAll(RegExp(r'[^0-9.]'), ''));
}

Future<void> foto(WidgetTester t, String nombre) async {
  await t.pump(const Duration(milliseconds: 400));
  final rb = marco.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final img = await t.runAsync(() => rb.toImage(pixelRatio: 1));
  final png = await t.runAsync(
    () => img!.toByteData(format: ui.ImageByteFormat.png),
  );
  File('$salida/$nombre.png').writeAsBytesSync(png!.buffer.asUint8List());
}

DatosCaja datosEjemplo() {
  final arts = <Map<String, dynamic>>[];
  final precios = <Map<String, dynamic>>[];
  const nombres = [
    'Arroz Tío Pelón 1,8 kg',
    'Frijoles negros Ducal 800 g',
    'Café Rey molido 500 g',
    'Leche Dos Pinos 1 L',
    'Huevos blancos x 15',
    'Aceite Clover 1,5 L',
    'Azúcar Doña María 2 kg',
    'Pan cuadrado Bimbo',
    'Atún Sardimar 140 g',
    'Papel higiénico Nevax x 4',
  ];
  const pre = [
    2150.0,
    1480.0,
    3290.0,
    765.0,
    2390.0,
    3990.0,
    1850.0,
    1640.0,
    1120.0,
    2480.0,
  ];
  const cats = [
    ('ABARROTES', 'GRANOS'),
    ('ABARROTES', 'GRANOS'),
    ('ABARROTES', 'BEBIDAS'),
    ('ABARROTES', 'BEBIDAS'),
    ('LACTEOS Y HUEVOS', ''),
    ('ABARROTES', 'ACEITES'),
    ('ABARROTES', 'GRANOS'),
    ('PANADERIA', ''),
    ('ABARROTES', 'ENLATADOS'),
    ('LIMPIEZA', 'HIGIENE'),
  ];
  for (var i = 0; i < nombres.length; i++) {
    arts.add({
      'codigo': 'P${100 + i}',
      'nombre': nombres[i],
      'barra': '74400${10000 + i}',
      'tarifa_iva': i == 3 ? 1 : 13,
      'codigo_tarifa_iva': i == 3 ? '02' : '08',
      'cabys': '2399999000000',
      'cabys_ok': 1,
      'naturaleza': '1',
      'fraccionable': 0,
      'costo': pre[i] * 0.7,
      'unidades_x_medida': 0,
      'categoria': cats[i].$1,
      'subcategoria': cats[i].$2,
    });
    precios.add({
      'articulo': 'P${100 + i}',
      'numero': 1,
      'precio': pre[i] / 1.13,
      'moneda': 'CRC',
      'descuento_fijo': 0,
      'descuento_maximo': 30,
      'utilidad_minima': 0,
      'descuento_caja': 0,
    });
  }
  return DatosCaja.desde(
    articulos: arts,
    precios: precios,
    clientes: [
      {
        'codigo': 'C001',
        'nombre': 'Supermercado La Esquina S.A.',
        'email_factura': 'compras@laesquina.cr',
        'email_general': 'info@laesquina.cr; compras@laesquina.cr',
        'cedula': '3101123456',
        'tipo_cedula': '02',
        'tipo_precio': 0,
        'plazo': 30,
      },
    ],
    catalogos: {
      'estacion': [
        {
          'clave': 'actual',
          'nombre': 'CAJA 3',
          'caja': '3',
          'oficina': '001',
          'bodega': '01',
          'tipo_precio': 1,
        },
      ],
      'tarifas_iva': [
        {'codigo': '01', 'nombre': 'Exento', 'porcentaje': 0},
        {'codigo': '04', 'nombre': 'IVA reducido 4%', 'porcentaje': 4},
        {'codigo': '08', 'nombre': 'IVA general 13%', 'porcentaje': 13},
      ],
      'medios_pago': [
        {'codigo': '01', 'descripcion': 'Efectivo', 'mostrar': 1},
        {
          'codigo': '02',
          'descripcion': 'Tarjeta',
          'mostrar': 1,
          'cuenta': '110107',
          'cuenta_nombre': 'Tarjetas BN',
        },
        {
          'codigo': '02',
          'descripcion': 'Tarjeta',
          'mostrar': 1,
          'cuenta': '110108',
          'cuenta_nombre': 'Tarjetas Bac',
        },
        {
          'codigo': '06',
          'descripcion': 'SINPE Móvil',
          'mostrar': 1,
          'cuenta': '110103',
          'cuenta_nombre': 'Sinpe Movil Bac',
        },
      ],
      'usuarios': [
        {
          'usuario': '00006',
          'nombre': 'Ana Rodríguez',
          'hash':
              r'$2y$10$abcdefghijklmnopqrstuuJ0r0sYb8V3S1x8t1Gm0V2k2K5n6Q5yW',
        },
        {
          'usuario': '00007',
          'nombre': 'Carlos Mora',
          'hash':
              r'$2y$10$abcdefghijklmnopqrstuuJ0r0sYb8V3S1x8t1Gm0V2k2K5n6Q5yW',
        },
      ],
      'parametros': [
        {
          'parametro': 29,
          'valor': '1',
        }, // archivar cotizaciones a histórico (captura 47)
      ],
      'permisos_usuario': [
        {'usuario': '00006', 'permiso': '653'},
        {'usuario': '00006', 'permiso': '104'},
        {'usuario': '00006', 'permiso': '059'}, // quitar líneas (capturas 33+)
        {
          'usuario': '00006',
          'permiso': '159',
        }, // Consumo de Personal (captura 44); sin 123 = A Cajas gris
        {
          'usuario': '00006',
          'permiso': '004',
        }, // descuento general (captura 49)
        {
          'usuario': '00006',
          'permiso': '034',
        }, // tipo de precio a todo (captura 50)
        {'usuario': '00006', 'permiso': '311'}, // crear clientes (captura 52)
        {'usuario': '00007', 'permiso': '653'},
      ],
    },
  );
}

void main() {
  final cfg = ConfigCaja(
    llave: 'fs1.${'a' * 64}',
    empresa: 'demoferre',
    empresaNombre: 'Ferretería Demo',
    guardada: DateTime(2026, 11, 25),
  );

  Future<void> preparar(
    WidgetTester t, {
    double w = 1440,
    double h = 900,
  }) async {
    await t.runAsync(fuentes); // E/S real: fuera del reloj falso de la prueba
    t.view.physicalSize = Size(w, h);
    t.view.devicePixelRatio = 1;
  }

  testWidgets('capturas', (t) async {
    // FS_ESCALA=1.3 → letra grande del teléfono (las fotos del dueño del 6-dic venían así).
    final escala = double.tryParse(Platform.environment['FS_ESCALA'] ?? '');
    if (escala != null) t.platformDispatcher.textScaleFactorTestValue = escala;
    await preparar(t);
    final tmp = Directory.systemTemp.createTempSync('fs_cap');
    final almacen = Almacen(tmp);
    final datos = datosEjemplo();
    final cajeros = Cajeros(datos.catalogos);

    await t.pumpWidget(
      app(PantallaConfiguracion(almacen: almacen, alGuardar: (_) {})),
    );
    await foto(t, '1-configuracion');

    await t.pumpWidget(
      app(
        PantallaEntrada(
          almacen: almacen,
          config: cfg,
          cajeros: cajeros,
          alEntrar: (_) {},
          alConfigurar: () {},
        ),
      ),
    );
    // El logo es un asset: se carga por fuera del reloj falso de la prueba.
    await t.runAsync(
      () => precacheImage(
        const AssetImage('assets/img/factupos.png'),
        t.element(find.byType(Scaffold).first),
      ),
    );
    await t.pump();
    await foto(t, '2-entrada');

    final cola = Cola(almacen, 'demoferre', cfg.llave);
    await t.pumpWidget(
      app(
        PantallaCaja(
          config: cfg,
          almacen: almacen,
          datos: datos,
          cola: cola,
          cajeros: cajeros,
          cajero: const Cajero('00006', 'Ana Rodríguez'),
          alSalir: () {},
        ),
      ),
    );
    await t.pump();
    await foto(t, '3-caja-vacia');

    for (final c in ['P100', '3*P103', 'P102', 'P105', '7440010008', 'P101']) {
      await t.enterText(find.byType(TextField).first, c);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump(const Duration(milliseconds: 300));
    }
    await t.pump(const Duration(seconds: 4));
    await foto(t, '4-caja-con-lineas');

    await t.enterText(find.byType(TextField).first, 'leche');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump(const Duration(milliseconds: 300));
    await t.enterText(find.byType(TextField).first, 'a');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump(const Duration(milliseconds: 300));
    await foto(t, '5-busqueda');
    // #4287: la búsqueda muestra el precio CON IVA (el de lista es pre / 1,13 → con IVA vuelve al de góndola).
    expect(
      t.widget<Text>(find.byKey(const Key('busqueda-precio-P100'))).data,
      '₡2,150.00',
    );
    expect(
      t.widget<Text>(find.byKey(const Key('busqueda-precio-P106'))).data,
      '₡1,850.00',
    );
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();

    await t.tap(find.widgetWithText(FilledButton, 'Efectivo'));
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.text('₡20,000'));
    await t.pump(const Duration(milliseconds: 300));
    await foto(t, '6-cobro-efectivo');
    await t.tap(find.text('Cancelar'));
    await t.pump(const Duration(milliseconds: 500));

    await t.tap(find.byTooltip('Editar (Ctrl+Enter)').first);
    await t.pump(const Duration(milliseconds: 500));
    await foto(t, '7-editar-linea');
    await t.tap(find.text('Cancelar'));
    await t.pump(const Duration(milliseconds: 500));

    // Barra de marcadas
    await t.tap(find.byType(Checkbox).first);
    await t.pump(const Duration(milliseconds: 400));
    await foto(t, '7b-marcadas');
    await t.tap(find.byType(Checkbox).first);
    await t.pump(const Duration(milliseconds: 300));
    // Consulta F6
    await t.sendKeyEvent(LogicalKeyboardKey.f6);
    await t.pump(const Duration(milliseconds: 500));
    await t.enterText(find.byType(TextField).last, 'cafe');
    await t.pump(const Duration(milliseconds: 300));
    await t.enterText(find.byType(TextField).last, 'Café');
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Café Rey molido 500 g').last);
    await t.pump(const Duration(seconds: 5));
    await foto(t, '7c-consulta');
    await t.tap(find.text('Cerrar'));
    await t.pump(const Duration(milliseconds: 500));
    // Opciones (F10) · fondo · cierre · favoritos
    await t.sendKeyEvent(LogicalKeyboardKey.f10);
    await t.pump(const Duration(milliseconds: 600));
    await foto(t, '7d-opciones');
    await t.tap(find.text('Ingreso de fondo'));
    await t.pump(const Duration(milliseconds: 600));
    await foto(t, '7e-fondo');
    await t.tap(find.text('Cancelar'));
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 400));
    }
    await t.sendKeyEvent(LogicalKeyboardKey.f10);
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 400));
    }
    await t.tap(find.text('Cierre de caja'));
    await t.runAsync(() => Future.delayed(const Duration(seconds: 2)));
    await t.pump(const Duration(milliseconds: 600));
    await foto(t, '7f-cierre');
    await t.tap(find.text('Cerrar').last);
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.byTooltip('Favoritos: los más vendidos y los suyos'));
    await t.runAsync(() => Future.delayed(const Duration(seconds: 1)));
    await t.pump(const Duration(milliseconds: 600));
    await foto(t, '7g-favoritos');
    await t.tap(find.text('Ocultar'));
    await t.pump(const Duration(milliseconds: 500));
    // Vistas de las líneas + letra por vista
    var actual = 'simple';
    for (final v in ['basica', 'detallada', 'full']) {
      await t.tap(find.text('Vista ${nombresVista[actual]!.toLowerCase()}  '));
      await t.pump(const Duration(milliseconds: 500));
      await t.tap(find.text('Vista ${nombresVista[v]!.toLowerCase()}  ').last);
      await t.pump(const Duration(milliseconds: 500));
      actual = v;
      await foto(t, '7h-vista-$v');
    }
    await t.tap(find.text('A+'));
    await t.pump();
    await t.tap(find.text('A+'));
    await t.pump(const Duration(milliseconds: 300));
    await foto(t, '7i-full-letra-mas');
    await t.tap(
      find.byTooltip('Cola de procesos: lo que falta enviar, en orden'),
    );
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(milliseconds: 200));
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
    }
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 500)));
    await t.pump(const Duration(milliseconds: 600));
    await foto(t, '7j-cola');
    await t.tap(find.text('Cerrar').last);
    await t.pump(const Duration(milliseconds: 500));
    // CF-006 · configuración de la estación (sin servidor: los datos de ejemplo de estacion_config_test)
    dialogoEstacion(t.element(find.byType(PantallaCaja)), _EstacionFalsa());
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(milliseconds: 200));
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
    }
    await foto(t, '7k-estacion');
    await t.tap(find.text('Cancelar').last);
    await t.pump(const Duration(milliseconds: 500));

    await t.pumpWidget(
      app(
        PantallaCaja(
          key: const ValueKey('cel'),
          config: cfg,
          almacen: almacen,
          datos: datos,
          cola: cola,
          cajeros: cajeros,
          cajero: const Cajero('00006', 'Ana Rodríguez'),
          alSalir: () {},
        ),
      ),
    );
    t.view.physicalSize = const Size(420, 860);
    await t.pump(const Duration(seconds: 1));
    await foto(t, '8-celular');
    // CF-006 en el CELULAR: pantalla completa, como la web (foto del dueño 18-dic).
    dialogoEstacion(t.element(find.byType(PantallaCaja)), _EstacionFalsa());
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(milliseconds: 200));
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
    }
    expect(find.byKey(const Key('cf006-cerrar')), findsOneWidget);
    await foto(t, '7l-estacion-cel');
    await t.drag(find.byType(ListView).last, const Offset(0, -520));
    await t.pump(const Duration(milliseconds: 300));
    await foto(t, '7m-estacion-cel-impresoras');
    await t.tap(find.byKey(const Key('cf006-cerrar')));
    await t.pump(const Duration(milliseconds: 500));
    for (final c in ['P100', '2*P104', 'P109']) {
      await t.enterText(find.byType(TextField).first, c);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump(const Duration(milliseconds: 300));
    }
    await t.pump(const Duration(seconds: 4));
    await foto(t, '9-celular-lineas');

    // FactuMóvil: SU pantalla (réplica de FactuMóvil web), con la venta en curso que quedó guardada.
    sabor = saborFactuMovil;
    await t.pumpWidget(
      app(
        PantallaCaja(
          key: const ValueKey('movil'),
          config: cfg,
          almacen: almacen,
          datos: datos,
          cola: cola,
          cajeros: cajeros,
          cajero: const Cajero('00006', 'Ana Rodríguez'),
          alSalir: () {},
        ),
      ),
    );
    await t.pump(const Duration(seconds: 1));
    await foto(t, '10-factumovil');
    await t.tap(find.byIcon(Icons.expand_more).first);
    await t.pump(const Duration(milliseconds: 400));
    await foto(t, '11-factumovil-cliente');
    await t.tap(find.byIcon(Icons.expand_less).first);
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Agregar artículo'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    Finder campo(String pista) => find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == pista,
    );
    await t.enterText(campo('Buscar artículo'), 'caf');
    await t.pump(const Duration(milliseconds: 400));
    await foto(t, '12-factumovil-buscar');
    await t.tap(find.text('Agregar').first);
    await t.pump(const Duration(seconds: 1));
    await t.enterText(campo('Buscar artículo'), 'arroz');
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('+').first);
    await t.tap(find.text('+').first);
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Agregar').first);
    await t.pump(const Duration(seconds: 1));
    await foto(t, '13-factumovil-agregado');
    await t.tap(find.text('Regresar').last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Seleccionar cliente'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.enterText(campo('Buscar cliente'), 'a');
    await t.pump(const Duration(milliseconds: 400));
    await foto(t, '14-factumovil-clientes');
    await t.tap(find.text('Regresar').last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await foto(t, '15-factumovil-final');
    // PM-001 Procesar → Definir (VP-001 Cobro de Factura)
    t
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first)
        .removeCurrentSnackBar(); // el aviso de abajo tapa el pie
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.text('Procesar'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await foto(t, '16-factumovil-procesar');
    await t.tap(find.text('Definir'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await foto(t, '17-factumovil-cobro');
    await t.tap(find.text('CRC5,000'));
    await t.pump();
    await t.tap(find.text('Todo Tarjetas Bac'));
    await t.pump();
    await t.drag(find.byType(ListView).last, const Offset(0, -700));
    await t.pump(const Duration(milliseconds: 400));
    await foto(t, '18-factumovil-cobro-pagos');
    await t.tap(find.text('Cancelar'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    // Venta a crédito: con un cliente que tiene plazo
    await t.tap(find.text('Seleccionar cliente'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.enterText(campo('Buscar cliente'), 'super');
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Supermercado La Esquina S.A.').last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    t
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first)
        .removeCurrentSnackBar();
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.text('Procesar'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Crédito').last);
    await t.pump();
    await t.pump(const Duration(seconds: 8));
    await foto(t, '19-factumovil-credito');
    // F2: adelanto / abono de una vez (VP-001 de la web) y días de crédito editables.
    await t.ensureVisible(find.byKey(const Key('fm-adelanto-monto')));
    await t.pump(const Duration(milliseconds: 300));
    expect(
      t.widget<TextField>(find.byKey(const Key('fm-adelanto-detalle'))).enabled,
      isFalse,
    );
    await t.enterText(find.byKey(const Key('fm-adelanto-monto')), '2000');
    await t.pump(const Duration(milliseconds: 300));
    expect(
      t.widget<TextField>(find.byKey(const Key('fm-adelanto-detalle'))).enabled,
      isTrue,
    );
    expect(find.textContaining('Saldo a crédito'), findsOneWidget);
    expect(
      find.text('Seleccione el medio de pago del adelanto'),
      findsOneWidget,
    );
    await t.enterText(
      find.byKey(const Key('fm-adelanto-comprobante')),
      'SINPE 555',
    );
    await t.pump(const Duration(milliseconds: 300));
    await foto(t, '19b-factumovil-credito-adelanto');
    // Gate PREPAGO (MRE-001): con internet, lo que frenaría la venta en el servidor sale ANTES de guardarla.
    await t.tap(find.byKey(const Key('fm-adelanto-medio')));
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.textContaining('110107').last);
    await t.pump(const Duration(milliseconds: 400));
    await t.enterText(find.byKey(const Key('fm-adelanto-detalle')), 'Abono');
    await t.pump(const Duration(milliseconds: 300));
    Map<String, dynamic>? revisada;
    conexionClientePrueba = () => MockClient((r) async {
      if (!r.url.path.endsWith('venta_prevalidar.php')) {
        return http.Response('', 503);
      }
      revisada = jsonDecode(r.body) as Map<String, dynamic>;
      // Lo que devuelve venta_guardas_previas + cotizacion_stock_revisar en demoferre.
      return http.Response(
        jsonEncode({
          'success': true,
          'ok': false,
          'errores': [
            'El cliente Supermercado La Esquina S.A. no tiene correo para la factura electrónica',
            'Línea 1: IMPERIAL 355 ML - Stock insuficiente (Disponible: 0, Solicitado: 6)',
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final enCola = cola.ventas.length;
    await t.tap(find.text('Confirmar').last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('No se puede facturar'), findsOneWidget);
    expect(find.textContaining('Stock insuficiente'), findsOneWidget);
    expect(revisada?['tipoPago'], 'credito');
    expect(cola.ventas.length, enCola); // NO se guardó
    await foto(t, '19c-factumovil-mre001');
    await t.tap(find.text('Entendido'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    conexionClientePrueba = null;
    // MFM-EDIT: editar una línea
    await t.tap(find.text('Arroz Tío Pelón 1,8 kg').first);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await foto(t, '20-factumovil-editar');
    await t.enterText(
      find
          .byWidgetPredicate((w) => w is TextField && w.controller?.text == '0')
          .first,
      '5',
    );
    await t.pump(const Duration(milliseconds: 300));
    await foto(t, '21-factumovil-editar-desc');
    await t.tap(find.text('Cancelar'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    // «Detalle / Serie»: se guarda con la línea y se ve bajo el nombre; después se borra (la venta queda igual)
    Future<void> detalle(String texto) async {
      await t.tap(
        find.textContaining('Arroz Tío Pelón 1,8 kg').first,
        warnIfMissed: false,
      );
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      // la ventana es una lista perezosa: con letra grande el campo no está construido hasta bajar
      await t.scrollUntilVisible(
        find.byKey(const Key('mfm-detalle')),
        200,
        scrollable: find
            .ancestor(of: find.text('REAL'), matching: find.byType(Scrollable))
            .first,
      );
      await t.pump();
      await t.enterText(find.byKey(const Key('mfm-detalle')), texto);
      await t.ensureVisible(find.widgetWithText(FilledButton, 'Guardar').last);
      await t.tap(find.widgetWithText(FilledButton, 'Guardar').last);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
    }

    await detalle('Serie SN-4471');
    expect(find.textContaining('Serie SN-4471'), findsOneWidget);
    await foto(t, '21b-factumovil-detalle-serie');
    await detalle('');
    expect(find.textContaining('Serie SN-4471'), findsNothing);
    // Cotizaciones (foto 12: en el celular salía en una columna de letras)
    Future<void> disco() async {
      for (var i = 0; i < 4; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await t.pump(const Duration(milliseconds: 300));
      }
    }

    await t.tap(find.text('Guardar').last);
    await disco();
    if (find.byType(AlertDialog).evaluate().isNotEmpty) {
      await t.enterText(find.byType(TextField).last, 'FIORELLA');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump(const Duration(seconds: 2));
    }
    t
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first)
        .removeCurrentSnackBar();
    await t.pump(const Duration(milliseconds: 500));
    await disco();
    t
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first)
        .removeCurrentSnackBar();
    await t.pump(const Duration(milliseconds: 500));
    await disco();
    t
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first)
        .clearSnackBars();
    await t.pump(const Duration(seconds: 1));
    await foto(t, '22a-factumovil-vacia');
    await t.tap(find.text('Cotizaciones'));
    await disco();
    await disco();
    await disco();
    await t.pump(const Duration(seconds: 1));
    await foto(t, '22-factumovil-cotizaciones');
    await t.tap(find.text('Regresar').last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    cola.ventas = [
      {
        'idProceso': '01-002-00027-125307-26',
        'estado': 'procesada',
        'total': 7205.8,
        'cliente': {'nombre': 'FIORELLA SANCHEZ SEQUEIRA'},
        'factura': {'numero': '00200001010000003353'},
        'paquete': {
          'cobradoEn': '2026-11-26T05:53:00-06:00',
          'tipoPago': 'contado',
          'agente': '00006',
          'total': 7205.8,
          'cliente': {'codigo': '4', 'nombre': 'FIORELLA SANCHEZ SEQUEIRA'},
          'clienteCompleto': {'cedula': '604830935'},
          'lineas': [
            {
              'codigo': '00000009',
              'nombre': 'COCA gorda',
              'cantidad': 2,
              'precio': 1330,
              'iva': 13,
              'total': 3005.8,
            },
            {
              'codigo': '00010006',
              'nombre': 'COCA 2',
              'cantidad': 2,
              'precio': 1858.41,
              'iva': 13,
              'total': 4200,
            },
          ],
          'pagos': [
            {'medio': '01', 'cuenta': '', 'monto': 2000},
            {'medio': '02', 'cuenta': '110107', 'monto': 5205.8},
          ],
        },
      },
      {
        'idProceso': '01-002-00027-131002-26',
        'estado': 'pendiente',
        'total': 12601.27,
        'cliente': {'nombre': 'Supermercado La Esquina S.A.'},
      },
    ];
    // Ventas del servidor (foto del dueño 28-nov): período + Mías/Todas + total; «Este equipo» = la lista de siempre.
    Map<String, dynamic>? pedidoReporte;
    Map? pedidoDetalle;
    Map<String, dynamic>? pedidoVentas;
    conexionClientePrueba = () => MockClient((r) async {
      if (r.url.path.endsWith('ventas_reporte.php')) {
        pedidoReporte = Map<String, dynamic>.from(jsonDecode(r.body) as Map);
        // El texto real que armó demoferre (ventas_reporte_armar_texto.php), con sus códigos de impresora.
        const e = '\x1B';
        return http.Response(
          jsonEncode({
            'success': true,
            'modo': 'articulos',
            'ancho': 32,
            'texto': [
              '$e@${e}3\x12$e\x61\x01$e!\x08VENTAS POR ARTICULO$e!\x00$e!\x00',
              '$e!\x00$e\x61\x01Al 28/11/2026',
              '$e!\x00$e\x61\x01Vendedor: Todos',
              '$e!\x00$e\x61\x01Impreso: 28/11/2026 16:21',
              '$e!\x00$e\x61\x00================================',
              'CANT  ARTICULO            TOTAL',
              '--------------------------------',
              '   20 FANTA 350ML     100,000.00',
              '   14 CHEQUEO MEDICO   89,382.39',
              '    9 ajo en polvo     84,615.38',
              '--------------------------------',
              '3 articulos               43 uds',
              '================================',
              '$e\x61\x00$e!\x18TOTAL:     CRC 273,997.77$e!\x00',
              '$e!\x00$e\x61\x00    *** FIN DEL REPORTE ***     ',
            ].join('\n'),
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (r.url.path.endsWith('venta_detalle_paso.php')) {
        pedidoDetalle = jsonDecode(r.body) as Map;
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'success': true,
              'documento': {
                'Numero': '00200001040000003060',
                'TipoDoc': '04',
                'Fecha': '28/11/2026 09:30',
                'CondicionVenta': '01',
                'AgenteCodigo': '00027',
                'UsuarioCodigo': '00027',
                'Total': 25800,
                'Estado': 2,
              },
              'cliente': {'Codigo': 'SN', 'Nombre': 'SIN NOMBRE'},
              'lineas': [
                {
                  'codigo': 'P100',
                  'nombre': 'Arroz Tío Pelón 1,8 kg',
                  'cantidad': 12,
                  'precioUnit': 1902.65,
                  'descPct': 0,
                  'ivaPct': 13,
                  'total': 25800,
                  'bodega': '01',
                  'tipoPrecio': '1',
                  'serie': '',
                },
              ],
              'detallePagos': [
                {'medioPago': '01', 'cuenta': '', 'monto': 25800},
              ],
            }),
          ),
          200,
        );
      }
      if (!r.url.path.endsWith('ventas_resumen.php')) {
        return http.Response('', 503);
      }
      pedidoVentas = Map<String, dynamic>.from(jsonDecode(r.body) as Map);
      final todas = jsonDecode(r.body)['ver'] == 'todas';
      Map<String, dynamic> doc(
        String num,
        String hora,
        String tipo,
        String cli,
        String usu,
        double total, {
        int estado = 2,
      }) => {
        'numero': num,
        'fecha': '2026-11-28T$hora',
        'tipo': tipo,
        'tipo_nombre': switch (tipo) {
          '03' => 'Nota crédito',
          '04' => 'Tiquete',
          _ => 'Factura',
        },
        'estado': estado,
        'estado_nombre': estado == 3 ? 'Nula' : 'Procesada',
        'cliente_codigo': 'X',
        'cliente': cli,
        'usuario': usu == 'Ana Solís' ? '00006' : '00027',
        'usuario_nombre': usu,
        'moneda': 'CRC',
        'total': total,
      };
      final mias = [
        doc(
          '00200001010000003353',
          '10:53:00',
          '01',
          'FIORELLA SANCHEZ SEQUEIRA',
          'Ana Solís',
          7205.8,
        ),
        doc(
          '00200001040000003061',
          '09:12:00',
          '04',
          'SIN NOMBRE',
          'Ana Solís',
          12410,
        ),
        doc(
          '00200001030000000412',
          '08:40:00',
          '03',
          'FIORELLA SANCHEZ SEQUEIRA',
          'Ana Solís',
          1502.9,
        ),
        doc(
          '00200001040000003058',
          '08:05:00',
          '04',
          'SIN NOMBRE',
          'Ana Solís',
          3500,
          estado: 3,
        ),
      ];
      final otras = [
        doc(
          '00200001040000003060',
          '09:30:00',
          '04',
          'SIN NOMBRE',
          'Jorge Marín',
          25800,
        ),
      ];
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'success': true,
            'puede_ver_otros': true,
            'ver': todas ? 'todas' : 'mias',
            'resumen': todas
                ? {
                    'ventas': 45415.8,
                    'ventas_n': 3,
                    'nc': 1502.9,
                    'nc_n': 1,
                    'neto': 43912.9,
                    'sin_sumar_n': 1,
                  }
                : {
                    'ventas': 19615.8,
                    'ventas_n': 2,
                    'nc': 1502.9,
                    'nc_n': 1,
                    'neto': 18112.9,
                    'sin_sumar_n': 1,
                  },
            'documentos': todas
                ? [...mias.take(1), ...otras, ...mias.skip(1)]
                : mias,
          }),
        ),
        200,
      );
    });
    await t.tap(find.text('Ventas'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await foto(t, '23-factumovil-ventas');
    await t.tap(find.text('Todas'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await foto(t, '23b-factumovil-ventas-todas');
    // Filtros de la web (9-dic): buscar, vendedor (con «Todas») y fichas por tipo.
    expect(find.byKey(const Key('ventas-buscar')), findsOneWidget);
    expect(find.text('Vendedor'), findsOneWidget);
    await t.tap(find.byKey(const Key('ventas-tipo-03')));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(pedidoVentas?['tipo'], '03');
    await t.enterText(find.byKey(const Key('ventas-buscar')), 'fiorella');
    await t.tap(find.byKey(const Key('ventas-buscar-btn')));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(pedidoVentas?['buscar'], 'fiorella');
    expect(pedidoVentas?['ver'], 'todas');
    await foto(t, '23f-factumovil-ventas-filtros');
    await t.enterText(find.byKey(const Key('ventas-buscar')), '');
    await t.tap(find.byKey(const Key('ventas-tipo-')));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(pedidoVentas?.containsKey('tipo'), isFalse);
    // Venta de OTRO equipo (servidor): con internet se abre su detalle (dueño 6-dic).
    await t.tap(find.textContaining('25,800.00').first);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(pedidoDetalle?['numero'], '00200001040000003060');
    expect(find.textContaining('Arroz Tío Pelón'), findsWidgets);
    await foto(t, '23e-factumovil-venta-servidor');
    await t.tap(find.byTooltip('Regresar').last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    // Reportes de la web (Detalle x Factura / x Artículo): el período y Mías/Todas de la pantalla.
    await t.tap(find.text('Detalle x Artículo'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(pedidoReporte?['modo'], 'articulos');
    expect(pedidoReporte?['ver'], 'todas');
    expect(find.textContaining('FANTA 350ML'), findsOneWidget);
    expect(find.text('Compartir'), findsOneWidget);
    expect(find.text('Imprimir'), findsOneWidget);
    await foto(t, '23d-factumovil-ventas-reporte');
    await t.tap(find.byIcon(Icons.close).last);
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Este equipo (envíos y reimprimir)'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await foto(t, '23c-factumovil-este-equipo');
    cola.ventas.removeWhere(
      (v) => v['paquete'] == null,
    ); // la venta de mentira: ya salió en la foto
    await t.tap(find.textContaining('FIORELLA').first);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await foto(t, '24-factumovil-detalle');
    await t.drag(find.byType(ListView).last, const Offset(0, -900));
    await t.pump(const Duration(milliseconds: 400));
    await foto(t, '25-factumovil-detalle-acciones');
    // NC desde el detalle (VE-020 + MNC-001), con el servidor de mentira: las respuestas son las REALES de demoferre.
    var nota = <Map<String, dynamic>>[];
    conexionClientePrueba = () => MockClient((r) async {
      final paso = r.url.queryParameters['paso'] ?? '';
      final linea = {
        'ArticuloCodigo': '00000009',
        'ArticuloNombre': 'COCA gorda',
        'ArticuloCantidad': '1.000',
        'ArticuloPrecio': '1330.00000',
        'ArticuloDescuentoPorcentage': '.000000',
        'ArticuloIvaTarifa': '13.00',
        'ArticuloIvaMonto': '172.90000',
        'ArticuloTotal': '1502.90',
        'ArticuloLineaId': '505601',
        'NumeroLinea': '16960',
      };
      final Map<String, dynamic> j = switch (paso) {
        'preparar' => {
          'success': true,
          'tipo': '03',
          'financiera': false,
          'factura': {
            'Numero': '00200001010000003353',
            'ClienteId': '823',
            'ClienteNombre': 'FIORELLA SANCHEZ SEQUEIRA',
            'MonedaCodigo': 'CRC',
          },
          'articulos': [
            {
              'ArticuloCodigo': '00000009',
              'ArticuloNombre': 'COCA gorda',
              'ArticuloCantidad': '2.000',
              'ArticuloPrecio': '1330.00000',
              'ArticuloTotal': '3005.80',
              'ArticuloDescuentoPorcentage': '.000000',
              'ArticuloLineaId': '16960',
              'ArticuloCantidadDisponible': 2,
              'NotasAplicadas': [],
            },
            {
              'ArticuloCodigo': '00010006',
              'ArticuloNombre': 'COCA 2',
              'ArticuloCantidad': '2.000',
              'ArticuloPrecio': '1858.41000',
              'ArticuloTotal': '4200.00',
              'ArticuloDescuentoPorcentage': '.000000',
              'ArticuloLineaId': '16961',
              'ArticuloCantidadDisponible': 1,
              'NotasAplicadas': [
                {
                  'tipo': 'NC',
                  'numero': '00200001030000000412',
                  'cantidad': 1,
                  'fecha': '20/11/2026',
                },
              ],
            },
          ],
          'motivos_referencia': [
            {'Codigo': '01', 'Descripcion': 'Anula documento de referencia'},
            {'Codigo': '03', 'Descripcion': 'Corrige monto'},
          ],
          'motivos_internos': [
            {'Codigo': '01', 'Descripcion': 'Devolución'},
            {'Codigo': '02', 'Descripcion': 'Devolución de mercadería'},
          ],
          'tipo_ref_default': '01',
          'avisos': [
            {
              'clase': 'alerta',
              'texto': 'Esta factura es de CONTADO: ya está cobrada.',
            },
          ],
          'permiso': '501',
          'puede_aplicar': true,
        },
        'iniciar' => {
          'success': true,
          'documento': 'ncd09029ncd',
          'recuperado': false,
        },
        'agregar' => () {
          nota = [linea];
          return <String, dynamic>{
            'success': true,
            'articulos': nota,
            'totales': {'merc_gravada': 1330, 'iva': 172.9, 'total': 1502.9},
          };
        }(),
        'destino' => {
          'success': true,
          'aplica': false,
          'razon':
              'Factura con pago múltiple: la nota queda como saldo a favor.',
          'medios': [
            {'medio': '01', 'nombre': 'Efectivo', 'monto': 2000},
            {'medio': '02', 'nombre': 'Tarjeta', 'monto': 5205.8},
          ],
          'opciones': [],
        },
        _ => {'success': false, 'error': 'no en la prueba'},
      };
      return http.Response(
        jsonEncode(j),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    await t.tap(find.text('Nota Crédito'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await foto(t, '26-factumovil-nota');
    await t.tap(find.text('COCA gorda').first);
    await t.pump();
    await t.tap(find.text('Agregar'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.drag(find.byType(ListView).last, const Offset(0, -600));
    await t.pump(const Duration(milliseconds: 400));
    await foto(t, '27-factumovil-nota-lineas');
    await t.tap(find.text('Aplicar'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await foto(t, '28-factumovil-nota-proceso');
    conexionClientePrueba = null;
    await t.tap(find.text('Cancelar'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byTooltip('Regresar'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byTooltip('Regresar'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Regresar').last); // la pantalla de Ventas
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    // Categorías (foto 7 del dueño): árbol con la copia del equipo + existencias del servidor.
    conexionClientePrueba = () => MockClient((r) async {
      final cods = (jsonDecode(r.body)['codigos'] as List).cast<String>();
      return http.Response(
        jsonEncode({
          'success': true,
          'stock': {for (final c in cods) c: c == 'P100' ? 0 : 24},
        }),
        200,
      );
    });
    await t.tap(find.text('Categorías'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await foto(t, '29-factumovil-categorias');
    await t.tap(find.text('ABARROTES'));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('GRANOS'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('+').first);
    await t.pump(const Duration(milliseconds: 300));
    await foto(t, '30-factumovil-categorias-rama');
    await t.tap(find.text('Agregar').first);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await foto(t, '31-factumovil-categorias-agregado');
    conexionClientePrueba = null;
    await t.tap(find.text('Regresar').last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await foto(t, '32-factumovil-tras-categorias');
    // Últimas compras del cliente (foto 5): se vacía la venta, se elige cliente y se repite el trato.
    cola.ventas.removeWhere(
      (v) => v['paquete'] == null,
    ); // la venta de mentira de la captura 23
    for (
      var k = 0;
      k < 5 && find.byType(Dismissible).evaluate().isNotEmpty;
      k++
    ) {
      await t.drag(find.byType(Dismissible).first, const Offset(-600, 0));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
    }
    await t.tap(find.text('Seleccionar cliente'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.enterText(campo('Buscar cliente'), 'super');
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Supermercado La Esquina S.A.').last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    t
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first)
        .removeCurrentSnackBar();
    await t.pump(const Duration(milliseconds: 500));
    await foto(t, '33-factumovil-vacia-con-cliente');
    conexionClientePrueba = () => MockClient((r) async {
      // Solo la ruta de últimas compras: la cola de envíos queda «sin conexión» (no recibe esta respuesta).
      if (!r.url.path.endsWith('ultimas_compras.php')) {
        return http.Response('', 503);
      }
      return http.Response(
        jsonEncode({
          'success': true,
          'articulos': [
            {
              'ArticuloCodigo': 'P101',
              'ArticuloNombre': 'Frijoles negros Ducal 800 g',
              'Fecha': '26/10/2026',
              'PrecioUnitario': 1800,
              'Descuento': 5,
              'Cantidad': 3,
              'TipoPrecio': 1,
              'Iva': 13,
              'Stock': 24,
              'Fraccionamiento': '0',
              'NaturalezaCodigo': '1',
              'Cabys': '2449001000000',
              'PrecioNeto': 1932.3,
            },
            {
              'ArticuloCodigo': 'X999',
              'ArticuloNombre': 'ARTICULO YA INACTIVO',
              'Fecha': '02/09/2026',
              'PrecioUnitario': 1500,
              'Descuento': 0,
              'Cantidad': 1,
              'TipoPrecio': 2,
              'Iva': 13,
              'Stock': 0,
              'Fraccionamiento': '0',
              'NaturalezaCodigo': '1',
              'Cabys': '2449001000000',
              'PrecioNeto': 1695,
            },
          ],
        }),
        200,
      );
    });
    await t.tap(find.text('Ver últimas compras del cliente'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await foto(t, '34-factumovil-ultimas');
    await t.tap(find.text('+').first);
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Agregar').first);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await foto(t, '35-factumovil-ultimas-agregado');
    conexionClientePrueba = null;
    await t.tap(find.text('Regresar').last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await foto(t, '36-factumovil-tras-ultimas');

    // ── #3957 Procesar › ENVIAR › Pedido (MFM-PED) — 1.er envío falla, «Reintentar» manda el MISMO transaccionId ──
    final envios = <Map<String, dynamic>>[];
    conexionClientePrueba = () => MockClient((r) async {
      if (!r.url.path.endsWith('cotizacion_enviar.php')) {
        return http.Response('', 503);
      }
      envios.add(jsonDecode(r.body) as Map<String, dynamic>);
      final cuerpo = envios.length == 1
          ? {'success': false, 'error': 'falla simulada'}
          : {
              'success': true,
              'numero': '00101010000000000085',
              'pedido_numero': '00000000000000000047',
              'pedido_corto': '47',
              'mensaje': 'Pedido enviado',
            };
      return http.Response.bytes(utf8.encode(jsonEncode(cuerpo)), 200);
    });
    t
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first)
        .removeCurrentSnackBar();
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.text('Procesar').last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await foto(t, '37-factumovil-procesar-enviar');
    await t.tap(find.text('Pedido').last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.tap(
      find.byType(Switch).last,
    ); // sin imprimir: la prueba no tiene impresora
    await t.pump();
    await foto(t, '38-factumovil-mfm-ped');
    await t.tap(find.text('Enviar').last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('falla simulada'), findsOneWidget);
    await t.tap(find.text('Reintentar').last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(envios.length, 2);
    expect(envios[0]['destino'], 'pedido');
    expect(
      (envios[0]['paquete'] as Map)['transaccionId'],
      (envios[1]['paquete'] as Map)['transaccionId'],
    );
    expect(((envios[0]['paquete'] as Map)['lineas'] as List).isNotEmpty, true);
    expect(find.textContaining('Pedido enviado — N.º 47'), findsOneWidget);
    await foto(t, '39-factumovil-pedido-enviado');

    // ── #3957 Correo y WhatsApp: guardar en el servidor (número) → cotizacion_paso.php con los archivos de la web ──
    final pasos = <(String, Map<String, dynamic>)>[];
    // MCL-001 completo (#3957): lo que el diálogo lee del servidor al abrir (GET con la llave).
    final pasosGet = <String>[];
    const mcl001 = <String, Object>{
      'cliente_datos_obtener.php': {
        'status': 'success',
        'data': {
          'ClienteCodigo': '00777',
          'ClienteEstadoCodigo': '1',
          'FechaCreado': '2026-11-28 09:30:00',
          'UltimaVenta': null,
          'CuentaPrincipal': '',
          'FechaNacimiento': '',
          'Tipo': 'Mayorista',
          'Zona': 'Escazú',
          'PorcentajeInteres': '0.00',
          'DiaCobro': '',
          'MontoContrato': '0.00',
          'DetalleContrato': '',
          'AgenteVentaCodigo': '00006',
          'TipoComision': '',
          'ProvinciaCodigo': '1',
          'CantonCodigo': '02',
          'DistritoCodigo': '03',
          'BarrioCodigo': '00',
        },
      },
      'provincias.php': {
        'success': true,
        'provincias': [
          {'Cod': '1', 'Nom': 'San José'},
          {'Cod': '2', 'Nom': 'Alajuela'},
        ],
      },
      'cantones.php': {
        'success': true,
        'cantones': [
          {'Cod': '01', 'Nom': 'San José'},
          {'Cod': '02', 'Nom': 'Escazú'},
        ],
      },
      'distritos.php': {
        'success': true,
        'distritos': [
          {'Cod': '01', 'Nom': 'Escazú'},
          {'Cod': '03', 'Nom': 'San Rafael'},
        ],
      },
      'barrios.php': {
        'success': true,
        'barrios': [
          {'Cod': '01', 'Nom': 'Guachipelín'},
        ],
      },
      'cliente_zonas_listar.php': {
        'success': true,
        'zonas': [
          {'Nombre': 'Centro'},
          {'Nombre': 'Escazú'},
        ],
      },
      'cliente_tipos_listar.php': {
        'success': true,
        'tipos': [
          {'Nombre': 'Detalle'},
          {'Nombre': 'Mayorista'},
        ],
      },
      'cliente_exoneracion_obtener.php': {'success': true, 'exoneraciones': []},
      'cliente_bitacora_obtener.php': {
        'success': true,
        'registros': [
          {
            'Fecha': '2026-11-28 09:30:00',
            'UsuarioCodigo': '00006',
            'Evento': 'Cliente creado desde FactuMóvil',
            'DetalleTipo': '',
          },
        ],
      },
    };
    conexionClientePrueba = () => MockClient((r) async {
      final ruta = r.url.path.split('/').last;
      if (r.method == 'GET' && mcl001.containsKey(ruta)) {
        pasosGet.add(ruta);
        return http.Response.bytes(
          utf8.encode(jsonEncode(mcl001[ruta])),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (ruta != 'cotizacion_enviar.php' &&
          ruta != 'cotizacion_paso.php' &&
          ruta != 'estado_cuenta_paso.php' &&
          ruta != 'cedula_consultar.php' &&
          ruta != 'articulo_precio_paso.php' &&
          ruta != 'cotizaciones_servidor.php') {
        return http.Response('', 503);
      }
      final b = jsonDecode(r.body) as Map<String, dynamic>;
      if (ruta == 'cedula_consultar.php') {
        pasos.add(('cedula', b));
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'success': true,
              'nombre': 'FERRETERIA EL CLAVO SOCIEDAD ANONIMA',
              'tipoIdentificacion': '02',
              'actividades': [
                {
                  'codigo': '4752.0',
                  'nombre': 'Venta de artículos de ferretería',
                  'predeterminada': true,
                },
                {
                  'codigo': '4663.0',
                  'nombre': 'Venta al por mayor de materiales de construcción',
                  'predeterminada': false,
                },
              ],
              'domicilio': {
                'provincia': 'San José',
                'canton': 'Escazú',
                'distrito': 'San Rafael',
              },
            }),
          ),
          200,
        );
      }
      final paso = r.url.queryParameters['paso'] ?? b['destino'] as String;
      pasos.add((ruta == 'cotizaciones_servidor.php' ? 'srv-$paso' : paso, b));
      if (ruta == 'cotizaciones_servidor.php') {
        const num = '00000000000000007728';
        final cuerpoSrv = switch (paso) {
          'listar' => {
            'success': true,
            'puede_ver_otros': false,
            'usuarios': [],
            'total': 1,
            'proformas': [
              {
                'Numero': num,
                'Fecha': '2026-12-02 10:15:00',
                'ClienteID': 'C001',
                'ClienteNombre': 'Supermercado La Esquina S.A.',
                'ClienteNombreComercial': 'Supermercado La Esquina S.A.',
                'UsuarioCodigo': '00006',
                'Estado': '2',
                'EstadoNombre': 'Guardada',
                'MonedaCodigo': 'CRC',
                'Total': '3660.48',
                'TotalLineas': 2,
              },
            ],
          },
          'pedidos' => {
            'success': true,
            'puede_abrir': true,
            'total': 1,
            'pedidos': [
              {
                'Numero': '00000000000000000045',
                'NumeroCorto': '45',
                'FechaEnvio': '2026-12-02 09:00:00',
                'ClienteID': 'SN',
                'ClienteNombre': 'MARIO ROJAS',
                'PedidoEstado': 1,
                'Items': 3,
                'MonedaCodigo': 'CRC',
                'Total': '7800.00',
              },
            ],
          },
          'obtener' => {
            'success': true,
            'exists': true,
            'proforma': {
              'Numero': num,
              'ClienteID': 'C001',
              'ClienteNombre': 'Supermercado La Esquina S.A.',
              'MonedaCodigo': 'CRC',
              'Estado': '2',
            },
            'lineas': [
              {
                'ArticuloCodigo': 'P100',
                'ArticuloCantidad': '2.000',
                'ArticuloVenta': '1800.00000',
                'ArticuloDescuentoPorcentage': '10.000000',
                'ArticuloTipoPrecio': '1 ',
                'ArticuloBodegaCodigo': '0',
              },
              {
                'ArticuloCodigo': 'P999',
                'ArticuloCantidad': '1.000',
                'ArticuloVenta': '500.00000',
                'ArticuloDescuentoPorcentage': '0',
                'ArticuloTipoPrecio': '1 ',
                'ArticuloBodegaCodigo': '0',
              },
            ],
          },
          _ => {'success': false, 'error': 'paso no simulado'},
        };
        return http.Response.bytes(utf8.encode(jsonEncode(cuerpoSrv)), 200);
      }
      final cuerpo = switch (paso) {
        'guardar' => {'success': true, 'numero': '00101010000000000090'},
        'correo' => {'success': true, 'message': 'ok'},
        'consumo' => {
          'success': true,
          'cliente': 'Supermercado La Esquina S.A.',
          'correo': {'ok': true},
          'impresion': null,
        },
        'stock' => {'success': true, 'valido': true, 'errores': []},
        'obtener' => {
          'success': true,
          'articulo': {
            'codigo': b['codigo'],
            'nombre': 'Café Rey molido 500 g',
            'iva': 13,
          },
          'precio': {'nivel': b['nivel'], 'precio': 2000, 'moneda': 'CRC'},
          'puede_editar': true,
        },
        'actualizar' => {
          'success': true,
          'precio_final': 2500,
          'moneda': 'CRC',
          'antes': 2000,
          'despues': 2500,
        },
        'wa_activo' => {'success': true, 'activo': false},
        'correo_pend' => {'success': true, 'message': 'ok'},
        'pdf_pend' => {
          'success': true,
          'filename': 'Pendientes_C001.pdf',
          'content': base64Encode(utf8.encode('%PDF-1.7 prueba')),
        },
        'historico' => {'success': true, 'numero': '00000000000000000321'},
        'pdf' => {
          'success': true,
          'filename': 'Cotizacion_00101010000000000090.pdf',
          'content': base64Encode(utf8.encode('%PDF-1.7 prueba')),
        },
        _ => {'success': true, 'telefono': '50688887777', 'duplicado': false},
      };
      return http.Response.bytes(utf8.encode(jsonEncode(cuerpo)), 200);
    });
    Future<void> armar() async {
      t
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first)
          .removeCurrentSnackBar();
      await t.pump(const Duration(milliseconds: 500));
      await t.tap(find.text('Agregar artículo'));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await t.enterText(campo('Buscar artículo'), 'caf');
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.text('Agregar').first);
      await t.pump(const Duration(seconds: 1));
      await t.tap(find.text('Regresar').last);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await t.tap(find.text('Seleccionar cliente'));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await t.enterText(campo('Buscar cliente'), 'super');
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.text('Supermercado La Esquina S.A.').last);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      t
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first)
          .removeCurrentSnackBar();
      await t.pump(const Duration(milliseconds: 500));
      await t.tap(find.text('Procesar').last);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
    }

    await armar();
    await t.tap(find.text('Correo').last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.enterText(find.byType(TextField).last, 'gerente@laesquina.cr');
    await t.pump();
    await foto(t, '40-factumovil-correo');
    await t.tap(find.text('Enviar').last);
    await t.pump();
    await t.pump(const Duration(seconds: 2));
    expect(pasos.map((p) => p.$1).toList(), ['guardar', 'correo']);
    expect(pasos[1].$2['numero'], '00101010000000000090');
    expect(
      (pasos[0].$2['paquete'] as Map).containsKey('cotizacionServidor'),
      isFalse,
    );
    // factura marcado + el escrito; general y el repetido no
    expect(pasos[1].$2['email'], 'compras@laesquina.cr,gerente@laesquina.cr');
    expect(find.textContaining('Correo enviado a 2'), findsOneWidget);
    await foto(t, '41-factumovil-correo-enviado');

    pasos.clear();
    await armar();
    await t.tap(find.text('WhatsApp').last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await foto(t, '42-factumovil-whatsapp-confirmar');
    await t.tap(find.text('Enviar').last);
    await t.pump();
    await t.pump(const Duration(seconds: 2));
    expect(pasos.map((p) => p.$1).toList(), ['guardar', 'whatsapp']);
    expect(pasos[1].$2, {'numero': '00101010000000000090', 'origen': 'A'});
    expect(find.textContaining('al 88887777'), findsOneWidget);
    await foto(t, '43-factumovil-whatsapp-enviado');

    // Compartir: guarda → PDF (base64) → archivo → hoja de compartir del sistema. En la prueba no hay plugins de
    // carpeta temporal ni de compartir: la app lo atrapa y avisa (lo que importa acá es el orden de los pedidos).
    pasos.clear();
    await armar();
    await t.tap(find.text('Compartir').last);
    await t.pump();
    await t.pump(const Duration(seconds: 2));
    expect(pasos.map((p) => p.$1).toList(), ['guardar', 'pdf']);
    expect(pasos[1].$2, {'numero': '00101010000000000090'});

    // Consumo de Personal (MFM-CON): guarda → registrar a la cuenta del cliente del documento, sin imprimir por defecto.
    pasos.clear();
    await armar();
    await t.tap(find.text('Consumo de Personal').last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await foto(t, '44-factumovil-consumo');
    await t.tap(find.text('Anotar').last);
    await t.pump();
    await t.pump(const Duration(seconds: 2));
    expect(pasos.map((p) => p.$1).toList(), ['guardar', 'consumo']);
    // Compartir guardó (090) pero no terminó (en la prueba no hay hoja de compartir): el documento siguió en pantalla y el
    // siguiente envío REEMPLAZA esa misma cotización en el servidor, no graba otra.
    expect(
      (pasos[0].$2['paquete'] as Map)['cotizacionServidor'],
      '00101010000000000090',
    );
    expect(pasos[1].$2, {
      'accion': 'registrar',
      'numero': '00101010000000000090',
      'cliente': 'C001',
      'imprimir': false,
    });
    expect(
      find.textContaining('Anotado a la cuenta de Supermercado'),
      findsOneWidget,
    );
    await foto(t, '45-factumovil-consumo-anotado');

    // IMPRIMIR › Ticket: el texto del tiquete de cotización en pantalla, SIN servidor.
    pasos.clear();
    await armar();
    await t.scrollUntilVisible(
      find.text('Ticket'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await t.pump();
    await t.tap(find.text('Ticket').last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(pasos, isEmpty);
    expect(find.text('Tiquete'), findsOneWidget);
    expect(find.textContaining('PRELIMINAR'), findsOneWidget);
    await foto(t, '46-factumovil-ticket');
    await t.tap(find.byIcon(Icons.close).last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));

    // OTROS › Histórico: guarda → existencias → archiva (sin imprimir) → pantalla limpia.
    await t.tap(find.text('Procesar').last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.scrollUntilVisible(
      find.text('Histórico'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await t.pump();
    await t.tap(find.text('Histórico').last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.tap(
      find.byType(Switch).last,
    ); // sin imprimir: la prueba no tiene impresora
    await t.pump();
    await foto(t, '47-factumovil-historico');
    await t.tap(find.text('Archivar').last);
    await t.pump();
    await t.pump(const Duration(seconds: 2));
    expect(pasos.map((p) => p.$1).toList(), ['guardar', 'stock', 'historico']);
    expect(pasos[2].$2['numero'], '00101010000000000090');
    expect(pasos[2].$2['usuario_codigo'], '00006');
    expect(find.textContaining('archivada en histórico'), findsOneWidget);
    expect(find.text('Sin artículos'), findsOneWidget);

    // Cliente › Estado de cuenta (MC-010): pendientes por correo, con correo adicional; WhatsApp gris (sin 221).
    pasos.clear();
    await armar();
    await t.tap(
      find.byIcon(Icons.close).last,
    ); // se cierra el Procesar que abre armar()
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byIcon(Icons.expand_more).first);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Estado de cuenta').last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('MC-010'), findsOneWidget);
    expect(
      find.textContaining('WhatsApp de la empresa deshabilitado'),
      findsOneWidget,
    );
    await t.enterText(
      find.widgetWithText(TextField, 'Correo adicional (opcional)'),
      'gerente@laesquina.cr',
    );
    await t.pump();
    await foto(t, '48-factumovil-estado-cuenta');
    await t.tap(find.text('Correo').last);
    await t.pump();
    await t.pump(const Duration(seconds: 2));
    expect(pasos.map((p) => p.$1).toList(), ['wa_activo', 'correo_pend']);
    expect(pasos[1].$2, {
      'cliente': 'C001',
      'moneda': 'CRC',
      'email_adicional': 'gerente@laesquina.cr',
    });
    expect(find.text('Estado de cuenta enviado por correo'), findsOneWidget);

    // Opciones › Descuento general (MFM-DES): 3 % a todas las líneas, sin servidor.
    var fotoOpciones = false;
    Future<void> menu(String op) async {
      t
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first)
          .removeCurrentSnackBar();
      await t.pump(const Duration(milliseconds: 500));
      await t.tap(find.byIcon(Icons.more_vert).first);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      if (!fotoOpciones) {
        fotoOpciones = true;
        expect(find.byKey(const Key('opciones-cerrar')), findsOneWidget);
        await foto(t, '29b-factumovil-opciones');
      }
      await t.scrollUntilVisible(
        find.text(op),
        150,
        scrollable: find.byType(Scrollable).last,
      );
      await t.pump();
      await t.tap(find.text(op).last);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
    }

    await t.tap(
      find.byIcon(Icons.expand_less).first,
    ); // se cierra el panel del cliente
    await t.pump();
    await menu('Descuento general');
    expect(find.text('MFM-DES'), findsOneWidget);
    await t.tap(find.text('3%'));
    await t.pump();
    await foto(t, '49-factumovil-descuento-general');
    await t.tap(find.text('Aplicar'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('d3%'), findsOneWidget);

    // Opciones › Tipo de precio a todas las líneas.
    await menu('Tipo de precio');
    expect(find.text('MFM-TPR'), findsOneWidget);
    await foto(t, '50-factumovil-tipo-precio');
    await t.tap(find.widgetWithText(OutlinedButton, 'P1'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('Precio P1 aplicado a 1 línea'), findsOneWidget);

    // Opciones › Mostrar en líneas: se apaga «Bodega» y la ficha B… desaparece de la línea.
    expect(find.textContaining(RegExp(r'^B\d')), findsWidgets);
    await t.tap(find.byIcon(Icons.more_vert).first);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.scrollUntilVisible(
      find.byKey(const Key('ver-bodega')),
      150,
      scrollable: find.byType(Scrollable).last,
    );
    await t.tap(find.byKey(const Key('ver-bodega')));
    await t.pump();
    await foto(t, '51-factumovil-mostrar-en-lineas');
    await t.tap(find.byKey(const Key('opciones-cerrar'))); // cierra Opciones
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining(RegExp(r'^B\d')), findsNothing);

    // Opciones › Cambiar moneda (MFM-MON, 11-dic): la venta pasa a USD con el TC de venta y vuelve a CRC.
    datos.catalogos['tipo_cambio'] = [
      {'moneda': 'USD', 'fecha': '2026-12-11', 'venta': 500},
    ];
    final totalCrc = doc0Total(t);
    await menu('Cambiar moneda');
    expect(find.text('MFM-MON'), findsOneWidget);
    await foto(t, '66-factumovil-cambiar-moneda');
    await t.tap(find.byKey(const Key('mfm-mon-USD')));
    await t.pumpAndSettle();
    await t.tap(find.text('Cambiar').last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('Moneda cambiada a USD'), findsOneWidget);
    expect(find.text('USD'), findsWidgets);
    await foto(t, '67-factumovil-en-dolares');
    // El cobro va en USD: un billete de ₡5,000 se pasa a dólares con el TC (10.00) y el pago viaja en USD.
    t
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first)
        .removeCurrentSnackBar();
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.text('Procesar'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Definir'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('USD 6.58'), findsWidgets);
    await t.tap(find.text('CRC5,000'));
    await t.pump();
    expect(
      find.text('USD 10.00'),
      findsOneWidget,
    ); // el pago, en la moneda de la factura
    expect(find.text('CRC 5,000.00'), findsOneWidget); // lo que se recibió
    await t.drag(find.byType(ListView).last, const Offset(0, -500));
    await t.pump(const Duration(milliseconds: 400));
    await foto(t, '68-factumovil-cobro-dolares');
    await t.tap(find.text('Cancelar'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await menu('Cambiar moneda');
    await t.tap(find.byKey(const Key('mfm-mon-CRC')));
    await t.pumpAndSettle();
    await t.tap(find.text('Cambiar').last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('Moneda cambiada a CRC'), findsOneWidget);
    expect(
      doc0Total(t),
      closeTo(totalCrc, 1),
    ); // ida y vuelta: a lo sumo decimales
    datos.catalogos.remove('tipo_cambio');

    // Cliente › Nuevo cliente (MCL-001 móvil): la cédula se consulta en Hacienda y llena nombre, tipo, dirección y
    // la actividad predeterminada; el cliente se crea en el equipo.
    await t.tap(
      find.byIcon(Icons.expand_more).first,
    ); // se abre el panel del cliente
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.text('Nuevo cliente').last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('MCL-001'), findsOneWidget);
    pasos.clear();
    await t.enterText(
      find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Cédula / ID *',
      ),
      '3101999888',
    );
    await t.tap(find.byIcon(Icons.travel_explore));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(pasos.single.$1, 'cedula');
    expect(pasos.single.$2, {'cedula': '3101999888'});
    expect(
      find.text('FERRETERIA EL CLAVO SOCIEDAD ANONIMA'),
      findsOneWidget, // el nombre quedó en su campo
    );
    expect(find.text('San José, Escazú, San Rafael'), findsOneWidget);
    expect(find.text('4752.0'), findsOneWidget); // la actividad predeterminada
    expect(find.text('02 - Cédula Jurídica'), findsOneWidget);
    await foto(t, '52-factumovil-nuevo-cliente');
    // Fichas como la web: Esencial abierta, Contacto · Clasificación · Crédito cerradas (se abren al tocarlas).
    await t.scrollUntilVisible(
      find.text('Crédito').last,
      200,
      scrollable: find
          .descendant(
            of: find.byType(Dialog),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await t.tap(find.text('Clasificación'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Exento de IVA'), findsOneWidget);
    await foto(t, '52b-factumovil-cliente-fichas');
    await t.scrollUntilVisible(
      find.text('Crear cliente'),
      150,
      scrollable: find.byType(Scrollable).last,
    );
    // El alta se guarda en el disco del equipo: E/S real, fuera del reloj falso.
    await t.runAsync(() async {
      await t.tap(find.text('Crear cliente'));
      await Future.delayed(const Duration(seconds: 2));
    });
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(
      find.textContaining(
        'FERRETERIA EL CLAVO SOCIEDAD ANONIMA creado en el equipo',
      ),
      findsOneWidget,
    );

    // MCL-001 completo (#3957): al editar salen TODAS las fichas de la web. Este cliente es PROVISIONAL (N-…, el
    // servidor todavía no lo conoce): no se pide su ficha, pero la ubicación se elige con los catálogos del servidor.
    t
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first)
        .clearSnackBars();
    await t.pump(const Duration(milliseconds: 500));
    pasosGet.clear();
    await t.tap(find.text('Editar cliente'));
    await t.pump();
    Future<void> redCliente() async {
      for (var i = 0; i < 8; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    await redCliente();
    expect(find.text('MCL-001'), findsOneWidget);
    expect(pasosGet, isNot(contains('cliente_datos_obtener.php')));
    expect(pasosGet, contains('provincias.php'));
    final cuerpoCliente = find
        .descendant(of: find.byType(Dialog), matching: find.byType(Scrollable))
        .first;
    await t.scrollUntilVisible(
      find.text('Comisiones'),
      200,
      scrollable: cuerpoCliente,
    );
    for (final f in ['Ubicación', 'Contrato', 'Comisiones']) {
      expect(find.text(f), findsOneWidget, reason: 'ficha $f');
    }
    await t.tap(find.text('Ubicación'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.ensureVisible(find.byKey(const ValueKey('mcl001-provincia-2-')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('mcl001-provincia-2-')));
    await t.pumpAndSettle();
    await t.tap(find.text('San José').last);
    await t.pump();
    await redCliente();
    await t.ensureVisible(find.byKey(const ValueKey('mcl001-canton-2-')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('mcl001-canton-2-')));
    await t.pumpAndSettle();
    await t.tap(find.text('Escazú').last);
    await t.pump();
    await redCliente();
    await t.ensureVisible(find.byKey(const ValueKey('mcl001-distrito-2-')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('mcl001-distrito-2-')));
    await t.pumpAndSettle();
    await t.tap(find.text('San Rafael').last);
    await t.pump();
    await redCliente();
    expect(find.text('San Rafael'), findsOneWidget);
    expect(find.byKey(const ValueKey('mcl001-barrio-1-')), findsOneWidget);
    await foto(t, '52c-factumovil-cliente-ubicacion');
    await t.tap(find.byKey(const Key('mcl001-cancelar')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));

    // Editar línea › «Editar precio en artículos» (MFM-PREC): solo aparece si cambió el precio oficial; lleva ese
    // precio al catálogo del servidor (articulo_precio_paso.php → los archivos de la web) y la copia del equipo.
    t
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first)
        .clearSnackBars();
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.text('Café Rey molido 500 g').first);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Editar precio en artículos'), findsNothing);
    await t.enterText(find.byType(TextField).first, '2500');
    await t.pump(const Duration(milliseconds: 300));
    pasos.clear();
    await t.scrollUntilVisible(
      find.text('Editar precio en artículos'),
      150,
      scrollable: find.byType(Scrollable).last,
    );
    await t.tap(find.text('Editar precio en artículos'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('MFM-PREC'), findsOneWidget);
    final dlg = find.byType(AlertDialog);
    // precargado con el precio que se puso + su neto con IVA 13 %
    expect(
      find.descendant(of: dlg, matching: find.text('2500.00')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dlg, matching: find.text('2825.00')),
      findsOneWidget,
    );
    await foto(t, '53-factumovil-precio-articulo');
    await t.tap(find.widgetWithText(FilledButton, 'Guardar').last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(pasos.map((p) => p.$1).toList(), ['obtener', 'actualizar']);
    expect(pasos[1].$2['precio'], 2500.0);
    expect(
      find.textContaining('Precio P1 actualizado en artículos: 2,500.00'),
      findsOneWidget,
    );
    await t.tap(
      find.text('Cancelar').last,
    ); // cierra el editor sin tocar la línea
    await t.pump();
    await t.pump(const Duration(seconds: 1));

    // #3957 F3 — Cotizaciones › «Servidor» / «Pedidos» (cotizaciones_servidor.php → los archivos de la web). Abrir una:
    // la venta en pantalla se guarda en «Este equipo», y las líneas llegan con el trato de la cotización.
    t
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first)
        .clearSnackBars();
    await t.pump(const Duration(milliseconds: 500));
    pasos.clear();
    await t.tap(find.text('Cotizaciones'));
    await disco();
    await disco();
    await disco();
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Servidor'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(pasos.last.$1, 'srv-listar');
    expect(pasos.last.$2['usuario'], '00006'); // «Mías» por defecto
    expect(find.text('Supermercado La Esquina S.A.'), findsOneWidget);
    expect(find.text('Guardada'), findsOneWidget);
    await foto(t, '54-factumovil-cotizaciones-servidor');
    await t.tap(find.text('Pedidos'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(pasos.last.$1, 'srv-pedidos');
    expect(find.text('Pendiente'), findsOneWidget);
    await foto(t, '55-factumovil-pedidos-servidor');
    await t.tap(find.text('Servidor'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Supermercado La Esquina S.A.').first);
    await t.pump();
    await disco();
    if (find.byType(AlertDialog).evaluate().isNotEmpty) {
      await t.enterText(find.byType(TextField).last, 'ANTES');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await disco();
    }
    // guardar la venta en «Este equipo» va al disco: se espera hasta que llegue el pedido al servidor
    for (var i = 0; i < 10 && pasos.last.$1 != 'srv-obtener'; i++) {
      await disco();
    }
    await t.pump(const Duration(seconds: 1));
    expect(pasos.last.$1, 'srv-obtener');
    expect(pasos.last.$2['numero'], '00000000000000007728');
    expect(
      find.textContaining(
        'Cotización 7728 abierta: 1 línea · 1 ya no están en el equipo (P999)',
      ),
      findsOneWidget,
    );
    expect(find.text('Arroz Tío Pelón 1,8 kg'), findsWidgets);
    await foto(t, '56-factumovil-cotizacion-abierta');

    // #3957 Existencias por bodega (articulo_stock.php + porBodega): la tarjeta de búsqueda dice «Stock N» de SU bodega
    // y la línea «st N» o, en rojo, «Falta N» (cantidad − existencia), como la web.
    existenciasEsperaTrasFalla = Duration.zero;
    final pedidosStock = <Map<String, dynamic>>[];
    conexionClientePrueba = () => MockClient((r) async {
      if (!r.url.path.endsWith('articulo_stock.php')) {
        return http.Response('', 503);
      }
      final b = jsonDecode(r.body) as Map<String, dynamic>;
      pedidosStock.add(b);
      final cods = (b['codigos'] as List).cast<String>();
      return http.Response(
        jsonEncode({
          'success': true,
          'stock': {for (final c in cods) c: 31},
          'bodegas': {
            for (final c in cods)
              c: c == 'P100' ? {'1': 1, '2': 30} : {'1': 24},
          },
        }),
        200,
      );
    });
    await t.tap(find.text('Agregar artículo'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.enterText(campo('Buscar artículo'), 'arroz');
    await t.pump(const Duration(milliseconds: 400));
    await disco();
    await t.pump(const Duration(milliseconds: 300));
    expect(pedidosStock.isNotEmpty, true);
    expect(pedidosStock.last['porBodega'], true);
    expect(
      find.text('Stock 1'),
      findsOneWidget,
    ); // bodega 01 de la estación = «1»
    await foto(t, '57-factumovil-buscar-existencias');
    await t.tap(find.text('Regresar').last);
    await t.pump();
    await disco();
    await t.pump(const Duration(milliseconds: 300));
    expect(
      find.text('Falta 1'),
      findsOneWidget,
    ); // 2 en la línea, 1 en la bodega
    await foto(t, '58-factumovil-lineas-existencias');
    // #3957 LOTES (parámetro 310 + maestro IN-013): la línea sin lote lleva «Sin lote» en rojo y no se cobra; tocarlo pide
    // los lotes al servidor (lotes_listar.php, el listado de la web) y el cajero elige uno con existencia que alcance.
    datos.parametros[310] = '1';
    datos.articulosLote.add('P100');
    final pedidosLote = <Map<String, dynamic>>[];
    conexionClientePrueba = () => MockClient((r) async {
      if (!r.url.path.endsWith('lotes_listar.php')) {
        return http.Response('', 503);
      }
      pedidosLote.add(jsonDecode(r.body) as Map<String, dynamic>);
      return http.Response(
        jsonEncode({
          'success': true,
          'requiere_lote': true,
          'lotes': [
            {
              'Lote': 'jul-21',
              'LoteFechaVence': '2026-11-30 00:00:00.000',
              'LoteFechaVenceFormato': '30/11/2026',
              'Cantidad': 1,
              'estado': 'vencido',
            },
            {
              'Lote': 'nov-26',
              'LoteFechaVence': '2026-12-20 00:00:00.000',
              'LoteFechaVenceFormato': '20/12/2026',
              'Cantidad': 12,
              'estado': 'proximo',
            },
            {
              'Lote': 'dic-26',
              'LoteFechaVence': '2027-06-30 00:00:00.000',
              'LoteFechaVenceFormato': '30/06/2027',
              'Cantidad': 40,
              'estado': 'ok',
            },
          ],
          'lote_asignado': null,
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    t.element(find.byType(PantallaCaja)).markNeedsBuild();
    await t.pump();
    expect(find.text('Sin lote'), findsOneWidget);
    await t.tap(find.byKey(const Key('fm-lote-P100')));
    await disco();
    await t.pump(const Duration(milliseconds: 300));
    expect(pedidosLote.single['articulo'], 'P100');
    expect(find.textContaining('no alcanza'), findsOneWidget); // jul-21: 1 < 2
    await foto(t, '59-factumovil-elegir-lote');
    await t.tap(find.text('Lote dic-26'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('L dic-26'), findsOneWidget);
    await foto(t, '59b-factumovil-linea-con-lote');
    // #3957 Opciones › Impresora: FactuPOS Print del equipo (ahí se empareja la Bluetooth con la cola de la estación).
    pingPrintPrueba = () async => {
      'ok': true,
      'version': '3.9.6',
      'colas': [
        {'code': '301', 'empresa': 'demoferre'},
      ],
    };
    final filaEst = (datos.catalogos['estacion'] as List).firstWhere(
      (e) => e['clave'] == 'actual',
    ) as Map;
    final estImp = filaEst['impresion'];
    filaEst['impresion'] = {
      'contado': {'ruta': 2, 'impresora': '301'},
      'credito': {'ruta': 2, 'impresora': '301'},
      'cotiza': {'ruta': 2, 'impresora': '301'},
      'comprobante': {'ruta': 4, 'impresora': '0310'},
    };
    await t.tap(find.byIcon(Icons.more_vert).first);
    await t.pump(const Duration(milliseconds: 400));
    await t.scrollUntilVisible(
      find.text('Impresora'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(Drawer),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Impresora'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('FactuPOS Print responde'), findsOneWidget);
    expect(find.text('Cola 301 · Bluetooth'), findsOneWidget);
    expect(
      find.textContaining('NO está configurada'),
      findsOneWidget,
    ); // la 310
    await foto(t, '60-factumovil-impresora');
    await t.tap(find.byIcon(Icons.close).last);
    await t.pump(const Duration(milliseconds: 400));
    if (estImp == null) {
      filaEst.remove('impresion');
    } else {
      filaEst['impresion'] = estImp;
    }
    pingPrintPrueba = null;
    // #3957 PUNTOS (MFM-PTS): ⋮ › «Usar puntos» pide al servidor el saldo y el tope de ESTA venta (puntos_paso.php, la
    // lógica de la web) y aplica el reparto como descuento; la barra «★ N puntos» muestra lo que se está usando.
    final pasosPts = <String>[];
    conexionClientePrueba = () => MockClient((r) async {
      if (!r.url.path.endsWith('puntos_paso.php')) {
        return http.Response('', 503);
      }
      final paso = r.url.queryParameters['paso'] ?? '';
      final b = jsonDecode(r.body) as Map<String, dynamic>;
      pasosPts.add(paso);
      final j = switch (paso) {
        'saldo' => {
          'success': true,
          'habilitado': true,
          'saldo': 121129,
          'valor': 1,
        },
        'disponible' => {
          'success': true,
          'habilitado': true,
          'ok': true,
          'saldo': 121129,
          'valor': 1,
          'tope': 380,
          'topeFactura': 380,
          'aplicadoPuntos': 0,
          'aplicadoMonto': 0,
        },
        _ => {
          'success': true,
          'plan': [
            {
              'numeroLinea': 1,
              'puntos': b['puntos'],
              'monto': b['puntos'],
              'otros': 0,
              'descuentoMonto': b['puntos'],
            },
          ],
        },
      };
      return http.Response(
        jsonEncode(j),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    await t.tap(find.byIcon(Icons.more_vert).first);
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    await t.scrollUntilVisible(
      find.text('Usar puntos'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(Drawer),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await t.tap(find.text('Usar puntos'));
    await t.pump();
    await disco();
    await t.pump(const Duration(milliseconds: 400));
    expect(pasosPts, ['disponible']);
    expect(find.text('MFM-PTS'), findsOneWidget);
    expect(find.text('380 puntos'), findsOneWidget);
    await foto(t, '61-factumovil-usar-puntos');
    await t.enterText(find.byType(TextField).last, '200');
    await t.tap(find.text('Aplicar'));
    await t.pump();
    await disco();
    await t.pump(const Duration(milliseconds: 400));
    expect(pasosPts, ['disponible', 'plan']);
    expect(find.textContaining('usando 200'), findsOneWidget);
    await foto(t, '61b-factumovil-puntos-aplicados');
    datos.parametros.remove(310);
    datos.articulosLote.clear();
    existenciasEsperaTrasFalla = const Duration(seconds: 30);
    conexionClientePrueba = null;
    sabor = saborFactuSuper;
    t.view.resetPhysicalSize();
    tmp.deleteSync(recursive: true);
  }, skip: salida.isEmpty);

  // #3957 (9-dic): fichas de MCL-001 que GUARDAN al momento, con un cliente que el servidor ya conoce.
  // Todo simulado: no sale nada a la red (ni WhatsApp ni correo).
  testWidgets(
    'MCL-001 fichas editables (exonerar, comisiones, bitácora, link)',
    (t) async {
      await preparar(t, w: 420, h: 860);
      final posts = <(String, Map<String, dynamic>, bool)>[];
      final gets = <String>[];
      var exos = <Map<String, dynamic>>[
        {
          'Id': '7',
          'ExDocumento': 'AL-00012345-24',
          'ExTipoDocumento': '04',
          'ExNombreInstitucionCodigo': '01',
          'ExFechaEmision': '2026-01-10 00:00:00',
          'Articulo': '1',
          'Inciso': '2',
          'ExPorcentajeExoneracion': 13,
          'ExNombreInstitucion': 'Ministerio de Hacienda',
          'FechaVencimiento': '2027-06-30 00:00:00',
          'TotalCabys': 2,
          'EsDefault': '1',
        },
      ];
      var coms = <Map<String, dynamic>>[
        {
          'Cod_Grupo': 'G1',
          'GrupoNombre': 'Herramientas',
          'd030': 5,
          'D3060': 3,
          'D60': 0,
        },
      ];
      var bita = <Map<String, dynamic>>[];
      Future<Map<String, dynamic>?> get(
        String ruta,
        Map<String, String> q,
      ) async {
        final r = ruta.split('/').last;
        gets.add(r);
        return switch (r) {
          'cliente_datos_obtener.php' => {
            'success': true,
            'data': {
              'Id': '15',
              'ClienteCodigo': '67',
              'ClienteNombre': 'JUAN LUIS PRUEBA',
              'Cedula': '109990888',
              'Telefonos': '8888-1111 / 2222-3333',
              'EmailGeneral': 'juan@ejemplo.cr',
            },
          },
          'cliente_exoneracion_obtener.php' => {
            'success': true,
            'exoneraciones': exos,
          },
          'cliente_comisiones_obtener.php' => {
            'success': true,
            'comisiones': coms,
            'grupos': [
              {'Cod': 'G1', 'Nom': 'Herramientas'},
              {'Cod': 'G2', 'Nom': 'Pinturas'},
            ],
          },
          'cliente_bitacora_obtener.php' => {
            'success': true,
            'registros': bita,
            'tipos': ['GENERAL', 'COBRO'],
          },
          'cliente_token_pedido_obtener.php' => {
            'status': 'success',
            'tiene_token': true,
            'url': 'https://factupos.com/pedido/?t=abc123',
            'wa_activo': true,
          },
          'cliente_link_pedido_estado.php' => {'estado': 'enviado'},
          _ => {'success': true},
        };
      }

      Future<Map<String, dynamic>?> post(
        String ruta,
        Map<String, dynamic> campos, {
        bool json = false,
      }) async {
        final r = ruta.split('/').last;
        posts.add((r, campos, json));
        switch (r) {
          case 'cliente_fichas_paso.php':
            return {
              'success': true,
              'tipos_exoneracion': [
                {'Cod': '04', 'Nom': 'Autorización Local Genérica'},
              ],
              'instituciones': [
                {'Cod': '01', 'Nom': 'Ministerio de Hacienda'},
              ],
              'puede_exonerar': true,
            };
          case 'cliente_bitacora_agregar.php':
            bita = [
              {
                'Fecha': '2026-12-09 10:00:00',
                'UsuarioCodigo': '00006',
                'Evento': campos['evento'],
                'DetalleTipo': campos['tipo'],
              },
            ];
            return {'success': true};
          case 'cliente_comisiones_guardar.php':
            if (campos['action'] == 'eliminar') coms = [];
            return {'success': true};
          case 'cliente_exoneracion_obtener.php':
            if (campos['action'] == 'eliminar') exos = [];
            return {'success': true, 'mensaje': 'Exoneración actualizada'};
          case 'cliente_link_pedido_enviar.php':
            return {
              'status': 'success',
              'modo': 'sistema',
              'envio_id': 5,
              'telefono': '88881111',
            };
        }
        return {'success': true};
      }

      await t.pumpWidget(
        app(
          Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () => dialogoClienteEditar(
                    ctx,
                    titulo: 'Editar cliente',
                    nota: 'Cliente 67',
                    esNuevo: false,
                    conFactura: false,
                    movil: true,
                    original: const {
                      'codigo': '67',
                      'nombre': 'JUAN LUIS PRUEBA',
                      'cedula': '109990888',
                    },
                    monedas: const [],
                    guardar: (_) async => (null, ''),
                    servidor: get,
                    servidorPost: post,
                  ),
                  child: const Text('abrir'),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('abrir'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(posts.map((p) => p.$1), contains('cliente_fichas_paso.php'));
      expect(gets, contains('cliente_token_pedido_obtener.php'));
      final cuerpo = find
          .descendant(
            of: find.byType(Dialog),
            matching: find.byType(Scrollable),
          )
          .first;
      // Link de pedido (al final de Esencial).
      await t.scrollUntilVisible(
        find.byKey(const Key('mcl001-link-wa')),
        200,
        scrollable: cuerpo,
      );
      expect(
        find.text('https://factupos.com/pedido/?t=abc123'),
        findsOneWidget,
      );
      await fotoSi(t, '62-factumovil-cliente-link');
      await t.tap(find.byKey(const Key('mcl001-link-wa')));
      await t.pump();
      await t.pump(const Duration(seconds: 3));
      final envio = posts.lastWhere(
        (p) => p.$1 == 'cliente_link_pedido_enviar.php',
      );
      expect(envio.$2, {
        'cliente_id': 15,
        'canal': 'whatsapp',
        'destino': '88881111',
      });
      expect(envio.$3, isTrue);
      expect(
        find.textContaining('WhatsApp ENVIADO al 88881111'),
        findsOneWidget,
      );

      // Exonerar: la tarjeta, «Nueva exoneración» y borrar.
      await t.scrollUntilVisible(
        find.text('Exonerar'),
        200,
        scrollable: cuerpo,
      );
      await t.tap(find.text('Exonerar'));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('AL-00012345-24'), findsOneWidget);
      expect(find.byKey(const Key('mcl001-exo-nueva')), findsOneWidget);
      await fotoSi(t, '63-factumovil-cliente-exonerar');
      // Tocar la tarjeta abre el formulario (MCL-EXO) con sus datos; Guardar la ACTUALIZA (exoneracion_id).
      await t.tap(find.byKey(const Key('mcl001-exo-7')));
      await t.pumpAndSettle();
      expect(find.text('AL-00012345-24'), findsWidgets);
      expect(find.text('10/01/2026'), findsOneWidget);
      await fotoSi(t, '63b-factumovil-cliente-exoneracion');
      await t.ensureVisible(find.byKey(const Key('exo-guardar')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('exo-guardar')));
      await t.pumpAndSettle();
      final guarda = posts.lastWhere(
        (p) => p.$1 == 'cliente_exoneracion_obtener.php',
      );
      expect(guarda.$2['action'], 'guardar');
      expect(guarda.$2['exoneracion_id'], '7');
      expect(guarda.$2['ExTipoDocumento'], '04');
      expect(guarda.$2['ExFechaEmision'], '10/01/2026');
      expect(guarda.$2['FechaVencimiento'], '30/06/2027');
      expect(guarda.$2.containsKey('nueva'), isFalse);
      await t.tap(find.byKey(const Key('exo-cerrar')));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Eliminar esta exoneración'));
      await t.pumpAndSettle();
      await t.tap(find.text('Eliminar').last);
      await t.pumpAndSettle();
      final borra = posts.lastWhere(
        (p) => p.$1 == 'cliente_exoneracion_obtener.php',
      );
      expect(borra.$2, {
        'action': 'eliminar',
        'cliente_id': '67',
        'exoneracion_id': '7',
      });
      expect(find.textContaining('AL-00012345-24'), findsNothing);
      expect(find.text('Sin exoneraciones.'), findsOneWidget);

      // Comisiones por grupo: se ven y se borran.
      await t.scrollUntilVisible(
        find.text('Comisiones'),
        200,
        scrollable: cuerpo,
      );
      await t.tap(find.text('Comisiones'));
      await t.pump(const Duration(milliseconds: 400));
      await t.scrollUntilVisible(
        find.byKey(const Key('mcl001-com-agregar')),
        200,
        scrollable: cuerpo,
      );
      expect(find.text('G1 · Herramientas'), findsOneWidget);
      await fotoSi(t, '64-factumovil-cliente-comisiones');
      await t.ensureVisible(find.byTooltip('Eliminar').last);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Eliminar').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Eliminar').last);
      await t.pumpAndSettle();
      expect(
        posts.lastWhere((p) => p.$1 == 'cliente_comisiones_guardar.php').$2,
        {'action': 'eliminar', 'cliente_id': '67', 'cod_grupo': 'G1'},
      );
      expect(find.text('G1 · Herramientas'), findsNothing);

      // Bitácora: escribir un registro.
      await t.scrollUntilVisible(
        find.text('Bitácora'),
        200,
        scrollable: cuerpo,
      );
      await t.tap(find.text('Bitácora'));
      await t.pump(const Duration(milliseconds: 400));
      await t.scrollUntilVisible(
        find.byKey(const Key('mcl001-bita-agregar')),
        200,
        scrollable: cuerpo,
      );
      await t.enterText(
        find.byKey(const Key('mcl001-bita-evento')),
        'Llamó para pedir estado de cuenta',
      );
      final sp = t.state<ScrollableState>(cuerpo).position;
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pumpAndSettle();
      sp.jumpTo(sp.maxScrollExtent);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('mcl001-bita-agregar')));
      await t.pumpAndSettle();
      expect(posts.last.$1, 'cliente_bitacora_agregar.php');
      expect(posts.last.$2, {
        'cliente_id': '67',
        'evento': 'Llamó para pedir estado de cuenta',
        'tipo': 'GENERAL',
      });
      expect(
        find.textContaining('Llamó para pedir estado de cuenta'),
        findsWidgets,
      );
      await fotoSi(t, '65-factumovil-cliente-bitacora');
      t.view.resetPhysicalSize();
    },
  );
}

class _EstacionFalsa extends EstacionConfig {
  _EstacionFalsa()
    : super(
        ConfigCaja(
          llave: 'x',
          empresa: 'demoferre',
          empresaNombre: 'Demo',
          guardada: DateTime(2026),
        ),
        '00006',
      );
  @override
  Future<(DatosEstacion?, String)> cargar() async =>
      (DatosEstacion.desde(respuestaGet()), '');
}
