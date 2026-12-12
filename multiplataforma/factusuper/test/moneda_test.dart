// #3957 (11-dic) — Opciones › Cambiar moneda de FactuMóvil (réplica de cotizacion_moneda_cambiar.php de la web):
// CRC ↔ USD convierte precio y costo con el TC de venta; al agregar, precio × TC_artículo / TC_documento; la venta viaja
// con su moneda/TC y los PAGOS en esa moneda (venta_transaccion rechaza pagos en otra).
import 'package:factusuper/caja/cajeros.dart';
import 'package:factusuper/caja/datos_caja.dart';
import 'package:factusuper/caja/documento.dart';
import 'package:flutter_test/flutter_test.dart';

DatosCaja _datos({bool conTc = true}) => DatosCaja.desde(
  articulos: [
    {
      'codigo': 'A1',
      'nombre': 'Martillo',
      'tarifa_iva': 13,
      'codigo_tarifa_iva': '08',
      'cabys': '2399999000000',
      'unidad': 'Unid',
      'naturaleza': '1',
      'fraccionable': 0,
      'costo': 1000,
      'moneda': 'CRC',
    },
    {
      'codigo': 'U1',
      'nombre': 'Taladro importado',
      'tarifa_iva': 13,
      'codigo_tarifa_iva': '08',
      'cabys': '2399999000000',
      'unidad': 'Unid',
      'naturaleza': '1',
      'fraccionable': 0,
      'costo': 40,
      'moneda': 'USD',
    },
  ],
  precios: [
    {'articulo': 'A1', 'numero': 1, 'precio': 5000, 'moneda': 'CRC'},
    {'articulo': 'U1', 'numero': 1, 'precio': 100, 'moneda': 'USD'},
  ],
  catalogos: {
    'estacion': [
      {
        'clave': 'actual',
        'bodega': '0',
        'tipo_precio': 1,
        'oficina': '001',
        'caja': '1',
      },
    ],
    'tipo_cambio': [
      if (conTc) ...[
        {'moneda': 'USD', 'fecha': '2026-12-10', 'venta': 495},
        {'moneda': 'USD', 'fecha': '2026-12-11', 'venta': 500},
      ],
    ],
  },
);

void main() {
  const cajero = Cajero('00006', 'Ana');

  test('CRC → USD divide precio y costo por el TC de venta más reciente; vuelta multiplica', () {
    final d = _datos();
    final doc = Documento(d, cajero);
    expect(doc.agregar(d.articuloExacto('A1')!, '2').ok, isTrue);
    expect(doc.cambiarMoneda('USD'), '');
    expect(doc.moneda, 'USD');
    expect(doc.tipoCambio, 500);
    final l = doc.lineas.single;
    expect(l.precio, 10); // 5000 / 500
    expect(l.precioLista, 10);
    expect(l.costo, 2); // 1000 / 500
    expect(doc.totales.total, closeTo(22.6, 0.001)); // 2 × 10 × 1.13
    expect(doc.cambiarMoneda('CRC'), '');
    expect(doc.lineas.single.precio, 5000);
    expect(doc.tipoCambio, 1);
  });

  test('agregar en una venta en USD: precio en USD queda igual, el de colones se divide; el costo va con la moneda del artículo', () {
    final d = _datos();
    final doc = Documento(d, cajero);
    expect(doc.cambiarMoneda('USD'), ''); // sin líneas: no pregunta nada
    expect(doc.agregar(d.articuloExacto('U1')!, '1').ok, isTrue);
    expect(doc.agregar(d.articuloExacto('A1')!, '1').ok, isTrue);
    expect(doc.lineas[0].precio, 100);
    expect(doc.lineas[0].costo, 40);
    expect(doc.lineas[1].precio, 10);
    expect(doc.lineas[1].costo, 2);
    expect(doc.precioPara('A1', 1)?.$1, 10);
  });

  test(
    'en colones, el artículo en dólares se multiplica (precio y costo, #955)',
    () {
      final d = _datos();
      final doc = Documento(d, cajero);
      expect(doc.agregar(d.articuloExacto('U1')!, '1').ok, isTrue);
      expect(doc.lineas.single.precio, 50000);
      expect(doc.lineas.single.costo, 20000);
    },
  );

  test('sin tipo de cambio no se cambia', () {
    final d = _datos(conTc: false);
    final doc = Documento(d, cajero);
    expect(doc.agregar(d.articuloExacto('A1')!, '1').ok, isTrue);
    expect(doc.cambiarMoneda('USD'), contains('No hay tipo de cambio'));
    expect(doc.moneda, 'CRC');
    expect(doc.lineas.single.precio, 5000);
  });

  test('el paquete viaja con la moneda y el TC, y los pagos en esa moneda', () {
    final d = _datos();
    final doc = Documento(d, cajero);
    expect(doc.agregar(d.articuloExacto('A1')!, '1').ok, isTrue);
    doc.cambiarMoneda('USD');
    final pq = doc.paquete(
      pagos: [
        {'medio': '01', 'cuenta': '', 'monto': 11.3},
      ],
      vuelto: 0,
      transaccionId: 't1',
      cuando: DateTime(2026, 12, 11, 10),
    );
    expect(pq['moneda'], 'USD');
    expect(pq['tipoCambio'], 500);
    expect((pq['documento'] as Map)['moneda'], 'USD');
    expect((pq['pagos'] as List).single['moneda'], 'USD');
    expect(pq['total'], 11.3);
  });

  test('se guarda y se restaura con su moneda; nuevo() vuelve a colones', () {
    final d = _datos();
    final doc = Documento(d, cajero);
    expect(doc.agregar(d.articuloExacto('A1')!, '1').ok, isTrue);
    doc.cambiarMoneda('USD');
    final m = doc.aMapa();
    final otro = Documento(d, cajero)..restaurar(m);
    expect(otro.moneda, 'USD');
    expect(otro.tipoCambio, 500);
    expect(otro.lineas.single.precio, 10);
    otro.nuevo();
    expect(otro.moneda, 'CRC');
    expect(otro.tipoCambio, 1);
    expect(simboloMoneda('USD'), r'$');
    expect(simboloMoneda('CRC'), '₡');
  });
}
