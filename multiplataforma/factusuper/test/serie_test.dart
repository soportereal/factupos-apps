// #3957 — «Detalle / Serie» de la línea (MFM-EDIT, como editar.js de la web): viaja en el paquete (el servidor lo graba en
// ProformaHija.ArticuloSerie y pasa a la factura), se guarda con la venta en curso y sale en el tiquete sin internet.
import 'package:factusuper/caja/cajeros.dart';
import 'package:factusuper/caja/datos_caja.dart';
import 'package:factusuper/caja/documento.dart';
import 'package:factusuper/impresion/sin_internet.dart';
import 'package:flutter_test/flutter_test.dart';

DatosCaja _datos() => DatosCaja.desde(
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
      'costo': 100,
      'moneda': 'CRC',
    },
  ],
  precios: [
    {'articulo': 'A1', 'numero': 1, 'precio': 2000, 'moneda': 'CRC'},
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
  cuando: DateTime(2026, 12, 6),
);

void main() {
  test('el detalle viaja en el paquete, se guarda y sale en el tiquete', () {
    final d = _datos();
    final doc = Documento(d, const Cajero('00006', 'Ana'));
    doc.agregar(d.articuloExacto('A1')!, '1');
    doc.agregar(d.articuloExacto('A1')!, '1');
    expect(doc.lineas.first.serie, '');
    doc.lineas.first.serie = 'Serie SN-4471 · garantía 6 meses';
    final total = doc.totales.total;

    final ls = (_pq(doc)['lineas'] as List).cast<Map>();
    expect(ls.first['serie'], 'Serie SN-4471 · garantía 6 meses');
    expect(doc.totales.total, total); // no toca montos

    // la venta en curso guardada en el equipo lo conserva
    final otra = Documento(d, doc.cajero)..restaurar(doc.aMapa());
    expect(otra.lineas.first.serie, 'Serie SN-4471 · garantía 6 meses');

    // tiquete armado en el equipo (sin internet)
    final loc = documentoLocal(_pq(doc), d);
    expect(
      ((loc['lineas'] as List).first as Map)['ArticuloSerie'],
      'Serie SN-4471 · garantía 6 meses',
    );
  });

  test('sin detalle: la línea guardada no lo lleva y el paquete va vacío', () {
    final d = _datos();
    final doc = Documento(d, const Cajero('00006', 'Ana'));
    doc.agregar(d.articuloExacto('A1')!, '1');
    expect((doc.aMapa()['lineas'] as List).first.containsKey('serie'), isFalse);
    expect((_pq(doc)['lineas'] as List).first['serie'], '');
  });
}
