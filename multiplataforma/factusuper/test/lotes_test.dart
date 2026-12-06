// #3957 — LOTES en FactuMóvil: el artículo con control de lote (parámetro 310 + maestro IN-013) sale solo con su lote;
// el lote viaja en la línea del paquete y en la venta guardada en el equipo.
import 'package:factusuper/caja/cajeros.dart';
import 'package:factusuper/caja/datos_caja.dart';
import 'package:factusuper/caja/documento.dart';
import 'package:flutter_test/flutter_test.dart';

DatosCaja _datos({String p310 = '1'}) => DatosCaja.desde(
  articulos: [
    for (final c in ['L1', 'A1'])
      {
        'codigo': c,
        'nombre': c == 'L1' ? 'Yogur lote' : 'Martillo',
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
    {'articulo': 'L1', 'numero': 1, 'precio': 500, 'moneda': 'CRC'},
    {'articulo': 'A1', 'numero': 1, 'precio': 2000, 'moneda': 'CRC'},
  ],
  catalogos: {
    'parametros': [
      {'parametro': 310, 'valor': p310},
    ],
    'articulos_lote': [
      {'codigo': 'l1 '},
    ],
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
  cuando: DateTime(2026, 12, 3),
);

void main() {
  test('llevaLote: parámetro 310 y el maestro de lotes', () {
    expect(_datos().llevaLote('L1'), isTrue);
    expect(_datos().llevaLote('A1'), isFalse);
    expect(_datos(p310: '0').llevaLote('L1'), isFalse);
  });

  test('FactuMóvil: sin lote no se factura; con lote, viaja en la línea', () {
    final d = _datos();
    final doc = Documento(d, const Cajero('00006', 'Ana'))..exigirLote = true;
    expect(doc.agregar(d.articuloExacto('L1')!, '2').ok, isTrue);
    expect(doc.agregar(d.articuloExacto('A1')!, '1').ok, isTrue);
    expect(
      doc.impedimento(),
      contains('Falta elegir el lote de: L1 Yogur lote'),
    );
    doc.lineas.first
      ..lote = 'jul-21'
      ..loteFecha = '2027-01-31';
    expect(doc.impedimento(), isEmpty);
    final ls = (_pq(doc)['lineas'] as List).cast<Map>();
    expect(ls[0]['lote'], 'jul-21');
    expect(ls[0]['loteFecha'], '2027-01-31');
    expect(ls[1].containsKey('lote'), isFalse);
    // la venta en curso guardada en el equipo conserva el lote
    final otra = lineaDesde(lineaAMapa(doc.lineas.first));
    expect(otra.lote, 'jul-21');
    expect(otra.loteFecha, '2027-01-31');
  });

  test('FactuSuper (sin exigirLote) no cambia', () {
    final d = _datos();
    final doc = Documento(d, const Cajero('00006', 'Ana'));
    expect(doc.agregar(d.articuloExacto('L1')!, '1').ok, isTrue);
    expect(doc.impedimento(), isEmpty);
  });
}
