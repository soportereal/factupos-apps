// #3957 — PUNTOS (MFM-PTS): el plan del servidor se aplica como descuento por monto en cada línea, viaja en el paquete
// (canjePuntos/canjeOtros), se guarda con la venta en curso, se quita volviendo al descuento de antes, y si la venta
// cambia (o cambia el cliente) el canje no se cobra sin revisarlo.
import 'package:factusuper/caja/cajeros.dart';
import 'package:factusuper/caja/datos_caja.dart';
import 'package:factusuper/caja/documento.dart';
import 'package:flutter_test/flutter_test.dart';

DatosCaja _datos() => DatosCaja.desde(
  articulos: [
    for (final c in ['A1', 'B1'])
      {
        'codigo': c,
        'nombre': c == 'A1' ? 'Martillo' : 'Clavos',
        'tarifa_iva': 13,
        'codigo_tarifa_iva': '08',
        'cabys': '2399999000000',
        'unidad': 'Unid',
        'naturaleza': '1',
        'fraccionable': 0,
        'costo': 100,
        'moneda': 'CRC',
      },
  ],
  precios: [
    {'articulo': 'A1', 'numero': 1, 'precio': 2000, 'moneda': 'CRC'},
    {'articulo': 'B1', 'numero': 1, 'precio': 500, 'moneda': 'CRC'},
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
  },
);

Map<String, dynamic> _pq(Documento doc) => doc.paquete(
  pagos: [
    {'medio': '01', 'cuenta': '', 'monto': doc.totales.total},
  ],
  vuelto: 0,
  transaccionId: 'x',
  cuando: DateTime(2026, 12, 5),
);

Documento _venta() {
  final d = _datos();
  final doc = Documento(d, const Cajero('00006', 'Ana'));
  doc.asignarCliente({'codigo': '25', 'nombre': 'Cliente con puntos'});
  doc.agregar(d.articuloExacto('A1')!, '1');
  doc.agregar(d.articuloExacto('B1')!, '2');
  doc.lineas[1].descuento = 5; // otro descuento que ya tenía
  doc.restaurar(doc.aMapa());
  return doc;
}

const _plan = [
  {'numeroLinea': 1, 'puntos': 150, 'otros': 0, 'descuentoMonto': 150},
  {'numeroLinea': 2, 'puntos': 40, 'otros': 50, 'descuentoMonto': 90},
];

void main() {
  test('aplicar: descuento por monto, viaja en el paquete y se guarda', () {
    final doc = _venta();
    final total = doc.totales.total;
    doc.puntosAplicar([for (final p in _plan) Map.of(p)]);
    expect(doc.puntosCanjeados, 190);
    expect(doc.puntosMonto, closeTo(190, 0.001));
    expect(doc.lineas[0].descuentoMonto, closeTo(150, 0.001));
    expect(doc.lineas[1].descuentoMonto, closeTo(90, 0.001));
    expect(doc.totales.total, closeTo(total - 190 * 1.13, 0.02));
    expect(doc.impedimento(), isEmpty);
    final ls = (_pq(doc)['lineas'] as List).cast<Map>();
    expect(ls[0]['canjePuntos'], 150);
    expect(ls[1]['canjePuntos'], 40);
    expect(ls[1]['canjeOtros'], 50);
    // la venta en curso guardada en el equipo conserva el canje y su firma
    final otra = Documento(doc.datos, doc.cajero)..restaurar(doc.aMapa());
    expect(otra.puntosCanjeados, 190);
    expect(otra.puntosVencidos, isFalse);
  });

  test('quitar: cada línea vuelve a su descuento de antes', () {
    final doc = _venta();
    final total = doc.totales.total;
    doc.puntosAplicar([for (final p in _plan) Map.of(p)]);
    final antes = doc.puntosQuitar();
    expect(antes, hasLength(2));
    expect(doc.puntosCanjeados, 0);
    expect(doc.lineas[0].descuentoMonto, 0);
    expect(doc.lineas[1].descuento, 5);
    expect(doc.lineas[1].descuentoMonto, closeTo(50, 0.001));
    expect(doc.totales.total, closeTo(total, 0.001));
    expect(
      (_pq(doc)['lineas'] as List).first.containsKey('canjePuntos'),
      isFalse,
    );
    // y se puede volver a poner igual (Cancelar en la ventana)
    doc.puntosAplicar(antes);
    expect(doc.puntosCanjeados, 190);
    expect(doc.lineas[1].descuentoMonto, closeTo(90, 0.001));
  });

  test('si la venta cambia, no se cobra sin revisar los puntos', () {
    final doc = _venta();
    doc.puntosAplicar([for (final p in _plan) Map.of(p)]);
    doc.cambiarCantidad(1, '1');
    expect(doc.puntosVencidos, isTrue);
    expect(doc.impedimento(), contains('vuelva a aplicarlos'));
  });

  test('otro cliente: el canje se quita solo', () {
    final doc = _venta();
    doc.puntosAplicar([for (final p in _plan) Map.of(p)]);
    doc.asignarCliente({'codigo': '99', 'nombre': 'Otro'});
    expect(doc.puntosCanjeados, 0);
    expect(doc.lineas[0].descuentoMonto, 0);
    expect(doc.impedimento(), isEmpty);
  });
}
